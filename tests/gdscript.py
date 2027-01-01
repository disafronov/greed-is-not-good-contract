"""Static GDScript analysis through the installed gdtoolkit parser.

The parser comes from the pinned gdtoolkit dev dependency, so the Python
checks use the same grammar and syntax support as gdformat and gdlint instead
of maintaining handwritten regular expressions for GDScript declarations.
"""

from __future__ import annotations

import ast
from dataclasses import dataclass, field
import json
from pathlib import Path
from typing import Any

from gdtoolkit.parser import parser as gdscript_parser
from lark import Token, Tree


@dataclass(frozen=True)
class FunctionInfo:
    """Signature and annotations extracted from one GDScript function."""

    name: str
    arguments: tuple[tuple[str, str, Any], ...]
    return_type: str
    annotations: tuple[tuple[str, tuple[Any, ...]], ...]


@dataclass
class ScriptInfo:
    """Top-level declarations extracted from one GDScript source file."""

    path: Path | None
    class_name: str | None = None
    extends: str | None = None
    constants: dict[str, Any] = field(default_factory=dict)
    constant_names: list[str] = field(default_factory=list)
    functions: dict[str, FunctionInfo] = field(default_factory=dict)
    imports: list[str] = field(default_factory=list)
    string_literals: list[str] = field(default_factory=list)


class _Missing:
    """Sentinel for a function parameter without a default value."""


MISSING = _Missing()


def _rule(node: Tree) -> str:
    """Return the grammar rule name of one parse tree node."""
    return str(node.data)


def _string_literal(token: Token) -> str:
    """Decode a GDScript string literal token into its Python value."""
    raw = str(token)
    try:
        value = json.loads(raw)
    except json.JSONDecodeError:
        value = ast.literal_eval(raw)
    if not isinstance(value, str):
        raise ValueError(f"not a string literal: {raw!r}")
    return value


def _literal(node: Any) -> Any:
    """Convert a constant expression tree into a Python literal."""
    if isinstance(node, Token):
        if node.type == "NUMBER":
            text = str(node)
            return float(text) if any(marker in text for marker in ".eE") else int(text)
        if node.type == "NAME":
            if node.value == "true":
                return True
            if node.value == "false":
                return False
            if node.value == "null":
                return None
        raise ValueError(f"unsupported literal token: {node!r} ({node.type})")
    if not isinstance(node, Tree):
        raise ValueError(f"unsupported literal node: {node!r}")
    rule = _rule(node)
    if rule == "string":
        token = next(child for child in node.children if isinstance(child, Token))
        return _string_literal(token)
    if rule == "expr":
        if len(node.children) == 1:
            return _literal(node.children[0])
        if len(node.children) == 2 and isinstance(node.children[0], Token):
            if node.children[0].value == "-":
                return -_literal(node.children[1])
        raise ValueError(f"unsupported expression: {node!r}")
    if rule == "array":
        return [
            _literal(child)
            for child in node.children
            if not (isinstance(child, Tree) and _rule(child) == "trailing_comma")
        ]
    raise ValueError(f"unsupported literal tree: {node!r}")


def _type_text(node: Any) -> str:
    """Return the textual GDScript type of an argument or return value."""
    if isinstance(node, Token):
        return str(node)
    if isinstance(node, Tree):
        return "".join(_type_text(child) for child in node.children)
    return "Variant"


def _annotation(tree: Tree) -> tuple[str, tuple[Any, ...]]:
    """Extract one annotation name and its literal arguments."""
    name = str(tree.children[0])
    arguments: list[Any] = []
    if len(tree.children) > 1 and isinstance(tree.children[1], Tree):
        args_tree = tree.children[1]
        if _rule(args_tree) == "annotation_args":
            arguments = [_literal(child) for child in args_tree.children]
    return name, tuple(arguments)


def _function(func_tree: Tree, annotations: list[tuple[str, tuple[Any, ...]]]) -> FunctionInfo:
    """Extract the signature and annotations of one function definition."""
    if _rule(func_tree) not in {"func_def", "static_func_def"}:
        raise ValueError(f"not a function definition: {func_tree!r}")
    header = func_tree.children[0]
    if _rule(header) != "func_header":
        header = next(child for child in func_tree.children if isinstance(child, Tree) and _rule(child) == "func_header")
    name = str(next(child for child in header.children if isinstance(child, Token) and child.type == "NAME"))
    args_tree = next(
        child
        for child in header.children
        if isinstance(child, Tree) and _rule(child) == "func_args"
    )
    arguments: list[tuple[str, str, Any]] = []
    for argument in args_tree.children:
        if not isinstance(argument, Tree):
            continue
        if _rule(argument) == "trailing_comma":
            continue
        children = list(argument.children)
        arg_name = str(children[0])
        if len(children) >= 2 and not (isinstance(children[1], Tree) and _rule(children[1]) == "expr"):
            arg_type = _type_text(children[1])
            rest = children[2:]
        else:
            arg_type = "Variant"
            rest = children[1:]
        default: Any = MISSING
        if rest:
            if len(rest) != 1:
                raise ValueError(f"unsupported parameter syntax: {argument!r}")
            default = _literal(rest[0])
        arguments.append((arg_name, arg_type, default))
    return_nodes = [
        child
        for child in header.children
        if not isinstance(child, Tree) and child is not header.children[0]
    ]
    return_type = "void"
    for child in return_nodes:
        if isinstance(child, Token) and child.type == "TYPE_HINT":
            return_type = str(child)
    return FunctionInfo(
        name=name,
        arguments=tuple(arguments),
        return_type=return_type,
        annotations=tuple(annotations),
    )


def _collect_strings_and_imports(node: Any, strings: list[str], imports: list[str]) -> None:
    """Walk a parse tree for string literals and preload/load dependencies."""
    if isinstance(node, Tree):
        rule = _rule(node)
        if rule == "string" and len(node.children) == 1 and isinstance(node.children[0], Token):
            strings.append(_string_literal(node.children[0]))
        if rule == "standalone_call" and node.children:
            callee = str(node.children[0])
            if callee in {"preload", "load"} and len(node.children) == 2:
                argument = node.children[1]
                if isinstance(argument, Tree) and _rule(argument) == "string":
                    strings.append(_string_literal(argument.children[0]))
                    imports.append(strings[-1])
        for child in node.children:
            _collect_strings_and_imports(child, strings, imports)


def parse_source(source: str, path: Path | None = None) -> ScriptInfo:
    """Parse one GDScript source string into its top-level contract data."""
    tree = gdscript_parser.parse(source)
    info = ScriptInfo(path=path)
    strings: list[str] = []
    imports: list[str] = []
    _collect_strings_and_imports(tree, strings, imports)
    info.string_literals = strings
    info.imports = list(dict.fromkeys(imports))

    pending_annotations: list[tuple[str, tuple[Any, ...]]] = []
    for child in tree.children:
        if not isinstance(child, Tree):
            continue
        rule = _rule(child)
        if rule == "classname_stmt":
            info.class_name = str(child.children[0])
        elif rule == "extends_stmt":
            info.extends = _type_text(child.children[0])
        elif rule == "const_stmt":
            const = child.children[0]
            const_rule = _rule(const)
            if const_rule == "const_inf":
                name = str(const.children[0])
                expression = const.children[1]
                info.constant_names.append(name)
                if not (
                    isinstance(expression, Tree)
                    and _rule(expression) == "expr"
                    and isinstance(expression.children[0], Tree)
                    and _rule(expression.children[0]) == "standalone_call"
                ):
                    info.constants[name] = _literal(expression)
            elif const_rule == "const_typed_assigned":
                name = str(const.children[0])
                expression = const.children[-1]
                info.constant_names.append(name)
                info.constants[name] = _literal(expression)
            pending_annotations = []
        elif rule == "annotation":
            pending_annotations.append(_annotation(child))
        elif rule in {"func_def", "static_func_def"}:
            function = _function(child, pending_annotations)
            info.functions[function.name] = function
            pending_annotations = []
        else:
            pending_annotations = []
    return info


def parse_script(path: Path) -> ScriptInfo:
    """Parse one GDScript file into its top-level contract data."""
    return parse_source(path.read_text(encoding="utf-8"), path)


def parse_function_declaration(declaration: str) -> FunctionInfo:
    """Parse a catalog ``func`` declaration line into a function signature."""
    tree = gdscript_parser.parse(declaration + "\n\tpass\n")
    functions = [
        child
        for child in tree.children
        if isinstance(child, Tree) and _rule(child) in {"func_def", "static_func_def"}
    ]
    if len(functions) != 1:
        raise ValueError(f"declaration is not one function: {declaration!r}")
    return _function(functions[0], [])
