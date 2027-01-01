"""Checker entrypoint and corrupted temporary fixture failure tests.

Each case copies the repository fixture into a temporary root, introduces one
deliberate contract corruption and asserts the checker exits non-zero with a
specific error substring chosen independently of the checker implementation.
That keeps the failure paths of the checkers themselves covered: a checker
that stops reporting one of these corruptions fails its fixture test.
"""

from __future__ import annotations

import pytest

from tests.helpers import (
    ROOT,
    copy_project_fixture,
    run_binding_checker,
    run_protocol_checker,
    update_json,
)


def _mutate_catalog(root, update):
    update_json(root / "docs/protocol/vectors/catalog.json", update)


def _mutate_vectors(root, update):
    update_json(root / "docs/protocol/vectors/vectors.json", update)


def _mutate_schema(root, schema_name, update):
    update_json(root / "docs/protocol/schemas" / schema_name, update)


def _replace_in_script(root, script_name, old, new):
    path = root / "godot" / script_name
    text = path.read_text(encoding="utf-8")
    assert old in text, f"{old!r} not found in {script_name}"
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def test_protocol_checker_cli_passes_on_repository():
    result = run_protocol_checker(ROOT)
    assert result.returncode == 0, result.stderr
    assert "protocol contract check passed: 11 schemas" in result.stdout
    assert "101 refs" in result.stdout
    assert "155 vectors" in result.stdout
    assert "36 accept, 119 reject" in result.stdout
    assert "1 semantic-only reject(s)" in result.stdout


def test_binding_checker_cli_passes_on_repository():
    result = run_binding_checker(ROOT)
    assert result.returncode == 0, result.stderr
    assert "RPC contract check passed: 13 declarations" in result.stdout


def _protocol_failure_cases():
    def schema_invalid_type(root):
        def update(schema):
            schema["properties"]["revision"]["type"] = "not-a-type"

        _mutate_schema(root, "lobby_snapshot.schema.json", update)

    def schema_unresolved_ref(root):
        def update(schema):
            schema["properties"]["table"]["$ref"] = "missing.schema.json"

        _mutate_schema(root, "match_snapshot.schema.json", update)

    def root_schema_mapping(root):
        def update(catalog):
            catalog["schema_validation"]["root_schemas"]["lobby_snapshot"] = (
                "wrong.schema.json"
            )

        _mutate_catalog(root, update)

    def metadata_version(root):
        def update(catalog):
            catalog["protocol"]["schema_version"] = 4

        _mutate_catalog(root, update)

    def metadata_audit_revision(root):
        def update(catalog):
            catalog["protocol"]["audit_revision"] = "deadbeef"

        _mutate_catalog(root, update)

    def normative_document_missing(root):
        (root / "docs/protocol.md").unlink()

    def enum_mismatch(root):
        def update(catalog):
            catalog["enums"]["colors"] = ["R", "G", "B"]

        _mutate_catalog(root, update)

    def field_list_mismatch(root):
        def update(catalog):
            catalog["fields"]["lobby_snapshot"].remove("locked_options")

        _mutate_catalog(root, update)

    def control_optional_mismatch(root):
        def update(catalog):
            catalog["fields"]["control_optional"] = ["pending_tile"]

        _mutate_catalog(root, update)

    def command_branch_count(root):
        def update(catalog):
            catalog["commands"].pop()

        _mutate_catalog(root, update)

    def rejection_codes_mismatch(root):
        def update(catalog):
            catalog["command_rejection"]["codes"].remove("engine_rejected")

        _mutate_catalog(root, update)

    def join_transient_unknown(root):
        def update(catalog):
            catalog["join_rejection"]["transient"].append("unknown_code")

        _mutate_catalog(root, update)

    def allowlist_unknown_rule(root):
        def update(catalog):
            catalog["schema_validation"]["semantic_only_rejects"][0]["rule"] = (
                "unknown_rule"
            )

        _mutate_catalog(root, update)

    def allowlist_removed(root):
        def update(catalog):
            catalog["schema_validation"]["semantic_only_rejects"] = []

        _mutate_catalog(root, update)

    def allowlist_schema_rejected_entry(root):
        def update(catalog):
            catalog["schema_validation"]["semantic_only_rejects"].append(
                {
                    "category": "chat_entry",
                    "name": "reject: sequence zero",
                    "rule": "ready_player_ids_subset_of_player_ids",
                }
            )

        _mutate_catalog(root, update)

    def allowlist_stale_entry(root):
        def update(catalog):
            catalog["schema_validation"]["semantic_only_rejects"].append(
                {
                    "category": "chat_entry",
                    "name": "reject: missing vector",
                    "rule": "ready_player_ids_subset_of_player_ids",
                }
            )

        _mutate_catalog(root, update)

    def vector_normative_accept_rejected(root):
        def update(vectors):
            for vector in vectors["vectors"]:
                if (
                    vector["category"] == "lobby_snapshot"
                    and vector["name"] == "reject: missing schema_version"
                ):
                    vector["normative"] = "accept"
                    return
            raise AssertionError("vector not found")

        _mutate_vectors(root, update)

    def vector_unknown_category(root):
        def update(vectors):
            vectors["vectors"].append(
                {
                    "category": "unknown",
                    "name": "fixture",
                    "base": "lobby_basic",
                    "normative": "accept",
                }
            )

        _mutate_vectors(root, update)

    def vector_unknown_base(root):
        def update(vectors):
            vectors["vectors"].append(
                {
                    "category": "lobby_snapshot",
                    "name": "fixture",
                    "base": "missing_base",
                    "normative": "accept",
                }
            )

        _mutate_vectors(root, update)

    def vector_invalid_normative(root):
        def update(vectors):
            vectors["vectors"].append(
                {
                    "category": "lobby_snapshot",
                    "name": "fixture",
                    "base": "lobby_basic",
                    "normative": "maybe",
                }
            )

        _mutate_vectors(root, update)

    def vectors_missing_structure(root):
        def update(vectors):
            vectors["bases"] = None

        _mutate_vectors(root, update)

    return [
        pytest.param(
            "schema-invalid-type",
            schema_invalid_type,
            "schema lobby_snapshot.schema.json: invalid draft 2020-12 schema:",
            id="schema-invalid-type",
        ),
        pytest.param(
            "schema-unresolved-ref",
            schema_unresolved_ref,
            "schema match_snapshot.schema.json: unresolved $ref 'missing.schema.json'",
            id="schema-unresolved-ref",
        ),
        pytest.param(
            "root-schema-mapping",
            root_schema_mapping,
            "catalog.json: schema_validation.root_schemas must match the documented category mapping",
            id="root-schema-mapping",
        ),
        pytest.param(
            "metadata-version",
            metadata_version,
            "catalog.json: protocol.schema_version: 4 does not match 3",
            id="metadata-version",
        ),
        pytest.param(
            "metadata-audit-revision",
            metadata_audit_revision,
            "catalog.json: protocol.audit_revision: 'deadbeef' does not match",
            id="metadata-audit-revision",
        ),
        pytest.param(
            "normative-document-missing",
            normative_document_missing,
            "catalog.json: normative document 'docs/protocol.md' does not exist",
            id="normative-document-missing",
        ),
        pytest.param(
            "enum-mismatch",
            enum_mismatch,
            "common.schema.json: color enum:",
            id="enum-mismatch",
        ),
        pytest.param(
            "field-list-mismatch",
            field_list_mismatch,
            "lobby_snapshot.schema.json: required fields:",
            id="field-list-mismatch",
        ),
        pytest.param(
            "control-optional-mismatch",
            control_optional_mismatch,
            "catalog.json: fields.control_optional:",
            id="control-optional-mismatch",
        ),
        pytest.param(
            "command-branch-count",
            command_branch_count,
            "command_request.schema.json: branch count:",
            id="command-branch-count",
        ),
        pytest.param(
            "rejection-codes-mismatch",
            rejection_codes_mismatch,
            "catalog.json: command_rejection.engine_rejected must be one of the codes",
            id="rejection-codes-mismatch",
        ),
        pytest.param(
            "join-transient-unknown",
            join_transient_unknown,
            "catalog.json: transient join codes not in codes: ['unknown_code']",
            id="join-transient-unknown",
        ),
        pytest.param(
            "allowlist-unknown-rule",
            allowlist_unknown_rule,
            "catalog.json: semantic_only_rejects[0] unknown rule 'unknown_rule'",
            id="allowlist-unknown-rule",
        ),
        pytest.param(
            "allowlist-removed",
            allowlist_removed,
            "vector lobby_snapshot/reject: ready player not seated: normative reject accepted by schema and absent from schema_validation.semantic_only_rejects",
            id="allowlist-removed",
        ),
        pytest.param(
            "allowlist-schema-rejected-entry",
            allowlist_schema_rejected_entry,
            "vector chat_entry/reject: sequence zero: allowlisted semantic-only reject is already rejected by its schema",
            id="allowlist-schema-rejected-entry",
        ),
        pytest.param(
            "allowlist-stale-entry",
            allowlist_stale_entry,
            "allowlist entry chat_entry/reject: missing vector: no matching normative reject accepted by its schema",
            id="allowlist-stale-entry",
        ),
        pytest.param(
            "vector-normative-accept-rejected",
            vector_normative_accept_rejected,
            "vector lobby_snapshot/reject: missing schema_version: normative accept rejected by schema:",
            id="vector-normative-accept-rejected",
        ),
        pytest.param(
            "vector-unknown-category",
            vector_unknown_category,
            "unknown category 'unknown'",
            id="vector-unknown-category",
        ),
        pytest.param(
            "vector-unknown-base",
            vector_unknown_base,
            "vector lobby_snapshot/fixture: unknown base: 'missing_base'",
            id="vector-unknown-base",
        ),
        pytest.param(
            "vector-invalid-normative",
            vector_invalid_normative,
            "invalid normative 'maybe'",
            id="vector-invalid-normative",
        ),
        pytest.param(
            "vectors-missing-structure",
            vectors_missing_structure,
            "vectors.json: missing bases object or vectors array",
            id="vectors-missing-structure",
        ),
    ]


@pytest.mark.parametrize("label,mutate,expected", _protocol_failure_cases())
def test_protocol_checker_detects_corrupted_fixture(tmp_path, label, mutate, expected):
    root = copy_project_fixture(tmp_path)
    mutate(root)
    result = run_protocol_checker(root)
    combined = result.stdout + result.stderr
    assert result.returncode != 0, combined
    assert expected in combined, combined


def _binding_failure_cases():
    def catalog_annotation(root):
        def update(catalog):
            catalog["rpcs"][0]["annotation"] = (
                '@rpc("authority", "call_remote", "reliable")'
            )

        _mutate_catalog(root, update)

    def catalog_direction_invalid(root):
        def update(catalog):
            catalog["rpcs"][0]["direction"] = "client"

        _mutate_catalog(root, update)

    def catalog_mode_mismatch(root):
        def update(catalog):
            catalog["rpcs"][0]["mode"] = "authority"

        _mutate_catalog(root, update)

    def catalog_sync_invalid(root):
        def update(catalog):
            catalog["rpcs"][0]["sync"] = "unreliable"

        _mutate_catalog(root, update)

    def catalog_transfer_invalid(root):
        def update(catalog):
            catalog["rpcs"][0]["transfer"] = "unreliable"

        _mutate_catalog(root, update)

    def catalog_channel_invalid(root):
        def update(catalog):
            catalog["rpcs"][0]["channel"] = 1

        _mutate_catalog(root, update)

    def catalog_contract_path_invalid(root):
        def update(catalog):
            catalog["rpcs"][0]["contract"] = "res://other/file.gd"

        _mutate_catalog(root, update)

    def catalog_contract_script_invalid(root):
        def update(catalog):
            catalog["rpcs"][0]["contract"] = (
                "res://addons/contract/godot/unknown.gd"
            )

        _mutate_catalog(root, update)

    def catalog_declaration_method_mismatch(root):
        def update(catalog):
            catalog["rpcs"][0]["method"] = "other"

        _mutate_catalog(root, update)

    def catalog_node_mismatch(root):
        def update(catalog):
            catalog["rpcs"][0]["node"] = "Game/Network/Other"

        _mutate_catalog(root, update)

    def catalog_missing_hook(root):
        def update(catalog):
            del catalog["rpcs"][0]["handler_hook"]

        _mutate_catalog(root, update)

    def catalog_missing_annotation(root):
        def update(catalog):
            del catalog["rpcs"][0]["annotation"]

        _mutate_catalog(root, update)

    def catalog_rpc_not_object(root):
        def update(catalog):
            catalog["rpcs"][0] = "not-an-object"

        _mutate_catalog(root, update)

    def catalog_missing_rpcs(root):
        def update(catalog):
            del catalog["rpcs"]

        _mutate_catalog(root, update)

    def script_annotation_changed(root):
        _replace_in_script(
            root,
            "lobby_contract.gd",
            '@rpc("any_peer", "call_remote", "reliable")\nfunc request_join',
            '@rpc("authority", "call_remote", "reliable")\nfunc request_join',
        )

    def script_declaration_changed(root):
        _replace_in_script(
            root,
            "lobby_contract.gd",
            "func request_join(player_name: String, protocol_version: int = -1) -> void:",
            "func request_join(player_name: String, protocol_version: int = -2) -> void:",
        )

    def script_missing_hook(root):
        _replace_in_script(
            root,
            "lobby_contract.gd",
            "func _handle_request_chat(_peer_id: int, _text: String) -> void:",
            "func _handle_request_chat_missing(_peer_id: int, _text: String) -> void:",
        )

    def script_extra_rpc(root):
        path = root / "godot" / "lobby_contract.gd"
        path.write_text(
            path.read_text(encoding="utf-8")
            + '\n@rpc("any_peer", "call_remote", "reliable")\nfunc request_extra() -> void:\n\tpass\n',
            encoding="utf-8",
        )

    def script_consumer_dependency(root):
        path = root / "godot" / "lobby_contract.gd"
        path.write_text(
            path.read_text(encoding="utf-8")
            + '\nconst CONSUMER := preload("res://game/client/game.gd")\n',
            encoding="utf-8",
        )

    def script_game_common_dependency(root):
        path = root / "godot" / "lobby_contract.gd"
        path.write_text(
            path.read_text(encoding="utf-8")
            + '\nvar _game_common := "res://addons/game_common/x.gd"\n',
            encoding="utf-8",
        )

    def script_unexpected_file(root):
        (root / "godot" / "extra.gd").write_text("extends Node\n", encoding="utf-8")

    return [
        pytest.param(
            "catalog-annotation",
            catalog_annotation,
            "catalog.json: rpcs[0] annotation",
            id="catalog-annotation",
        ),
        pytest.param(
            "catalog-direction-invalid",
            catalog_direction_invalid,
            "catalog.json: rpcs[0] invalid direction 'client'",
            id="catalog-direction-invalid",
        ),
        pytest.param(
            "catalog-mode-mismatch",
            catalog_mode_mismatch,
            "catalog.json: rpcs[0] mode 'authority' does not match 'client_to_server'",
            id="catalog-mode-mismatch",
        ),
        pytest.param(
            "catalog-sync-invalid",
            catalog_sync_invalid,
            "catalog.json: rpcs[0] sync must be 'call_remote'",
            id="catalog-sync-invalid",
        ),
        pytest.param(
            "catalog-transfer-invalid",
            catalog_transfer_invalid,
            "catalog.json: rpcs[0] transfer must be 'reliable'",
            id="catalog-transfer-invalid",
        ),
        pytest.param(
            "catalog-channel-invalid",
            catalog_channel_invalid,
            "catalog.json: rpcs[0] channel must be 0",
            id="catalog-channel-invalid",
        ),
        pytest.param(
            "catalog-contract-path-invalid",
            catalog_contract_path_invalid,
            "catalog.json: rpcs[0] invalid contract path",
            id="catalog-contract-path-invalid",
        ),
        pytest.param(
            "catalog-contract-script-invalid",
            catalog_contract_script_invalid,
            "catalog.json: rpcs[0] invalid contract script 'unknown.gd'",
            id="catalog-contract-script-invalid",
        ),
        pytest.param(
            "catalog-declaration-method-mismatch",
            catalog_declaration_method_mismatch,
            "catalog.json: rpcs[0] declaration does not declare 'other'",
            id="catalog-declaration-method-mismatch",
        ),
        pytest.param(
            "catalog-node-mismatch",
            catalog_node_mismatch,
            "catalog.json: rpcs[0] node 'Game/Network/Other' does not match network_paths.LOBBY",
            id="catalog-node-mismatch",
        ),
        pytest.param(
            "catalog-missing-hook",
            catalog_missing_hook,
            "catalog.json: rpcs[0] missing handler_hook",
            id="catalog-missing-hook",
        ),
        pytest.param(
            "catalog-missing-annotation",
            catalog_missing_annotation,
            "catalog.json: rpcs[0] needs string annotation and declaration",
            id="catalog-missing-annotation",
        ),
        pytest.param(
            "catalog-rpc-not-object",
            catalog_rpc_not_object,
            "catalog.json: rpcs[0] must be an object",
            id="catalog-rpc-not-object",
        ),
        pytest.param(
            "catalog-missing-rpcs",
            catalog_missing_rpcs,
            "catalog.json: missing rpcs array",
            id="catalog-missing-rpcs",
        ),
        pytest.param(
            "script-annotation",
            script_annotation_changed,
            "RPC declarations differ from the catalog: lobby_contract.gd",
            id="script-annotation",
        ),
        pytest.param(
            "script-declaration",
            script_declaration_changed,
            "RPC declarations differ from the catalog: lobby_contract.gd",
            id="script-declaration",
        ),
        pytest.param(
            "script-missing-hook",
            script_missing_hook,
            "Missing contract handler hook '_handle_request_chat' in lobby_contract.gd",
            id="script-missing-hook",
        ),
        pytest.param(
            "script-extra-rpc",
            script_extra_rpc,
            "RPC declarations differ from the catalog: lobby_contract.gd",
            id="script-extra-rpc",
        ),
        pytest.param(
            "script-consumer-dependency",
            script_consumer_dependency,
            "Consumer dependency in lobby_contract.gd",
            id="script-consumer-dependency",
        ),
        pytest.param(
            "script-game-common-dependency",
            script_game_common_dependency,
            "Consumer dependency in lobby_contract.gd",
            id="script-game-common-dependency",
        ),
        pytest.param(
            "script-unexpected-file",
            script_unexpected_file,
            "Unexpected binding files: ['extra.gd']",
            id="script-unexpected-file",
        ),
    ]


@pytest.mark.parametrize("label,mutate,expected", _binding_failure_cases())
def test_binding_checker_detects_corrupted_fixture(tmp_path, label, mutate, expected):
    root = copy_project_fixture(tmp_path)
    mutate(root)
    result = run_binding_checker(root)
    combined = result.stdout + result.stderr
    assert result.returncode != 0, combined
    assert expected in combined, combined
