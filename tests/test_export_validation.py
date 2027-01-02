"""Unit tests for the shared Godot export validation tools."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools" / "export_validation"
sys.path.insert(0, str(TOOLS))

import check_logs  # noqa: E402
import pck  # noqa: E402


def _log(tmp_path: Path, name: str, text: str) -> Path:
    path = tmp_path / name
    path.write_text(text, encoding="utf-8")
    return path


def test_scan_log_accepts_a_healthy_log(tmp_path):
    log = _log(tmp_path, "healthy.log", "Godot Engine v4.7.2\nRun complete\n")
    assert check_logs.scan_log(log) == []


@pytest.mark.parametrize("marker", check_logs.FAULT_MARKERS)
def test_scan_log_reports_every_fault_marker(tmp_path, marker):
    log = _log(tmp_path, "fault.log", f"before\nnoise {marker} noise\nafter\n")
    assert check_logs.scan_log(log) == [f"{log}:2: noise {marker} noise"]


def test_scan_log_matches_markers_case_insensitively(tmp_path):
    log = _log(tmp_path, "case.log", "script error: bad\ninvalid rpc call\n")
    faults = check_logs.scan_log(log)
    assert faults == [
        f"{log}:1: script error: bad",
        f"{log}:2: invalid rpc call",
    ]


def test_scan_log_skips_allowed_lines_but_reports_the_rest(tmp_path):
    log = _log(
        tmp_path,
        "allowed.log",
        "ERROR: expected one\nSCRIPT ERROR: unexpected\n",
    )
    faults = check_logs.scan_log(log, allowed=("ERROR: expected",))
    assert faults == [f"{log}:2: SCRIPT ERROR: unexpected"]


def test_scan_log_limits_matching_lines_per_substring(tmp_path):
    log = _log(
        tmp_path,
        "limited.log",
        "ERROR: expected 1\nERROR: expected 2\nERROR: expected 3\n",
    )
    assert check_logs.scan_log(
        log, limited=(("ERROR: expected", 2),)
    ) == [f"{log}:3: ERROR: expected 3"]
    assert len(check_logs.scan_log(log, limited=(("ERROR: expected", 0),))) == 3


def test_main_reports_clean_and_faulty_logs(tmp_path, capsys):
    clean = _log(tmp_path, "clean.log", "Godot Engine v4.7.2\n")
    assert check_logs.main([str(clean)]) == 0
    assert capsys.readouterr().err == ""

    faulty = _log(tmp_path, "faulty.log", "start\nERROR: broken\n")
    assert check_logs.main([str(faulty)]) == 1
    captured = capsys.readouterr()
    assert "LOG_FAULT" in captured.err
    assert f"{faulty}:2: ERROR: broken" in captured.err


def test_main_reports_missing_logs(tmp_path, capsys):
    missing = tmp_path / "missing.log"
    assert check_logs.main([str(missing)]) == 1
    assert f"{missing}: missing log" in capsys.readouterr().err


def test_main_applies_allow_and_glob_scoped_rules(tmp_path, capsys):
    first = _log(tmp_path, "first.log", "ERROR: ignored here\n")
    second = _log(tmp_path, "second.log", "ERROR: ignored here\n")
    assert check_logs.main(
        [str(first), str(second), "--allow-in", "first.log:ERROR: ignored"]
    ) == 1
    captured = capsys.readouterr()
    assert "LOG_FAULT" in captured.err
    assert str(first) not in captured.err
    assert f"{second}:1: ERROR: ignored here" in captured.err

    assert check_logs.main([str(first), "--allow", "ERROR: ignored"]) == 0
    assert capsys.readouterr().err == ""


def test_main_applies_count_limited_rules(tmp_path, capsys):
    log = _log(tmp_path, "limited.log", "ERROR: expected 1\nERROR: expected 2\n")
    assert check_logs.main(
        [str(log), "--allow-count-in", "limited.log:1:ERROR: expected"]
    ) == 1
    captured = capsys.readouterr()
    assert f"{log}:2: ERROR: expected 2" in captured.err
    assert f"{log}:1:" not in captured.err


@pytest.mark.parametrize(
    "argument",
    [
        "missing-colon",
        "log:missing-count",
        "log:not-a-count:substring",
        "log:-1:substring",
    ],
)
def test_main_rejects_invalid_count_rule_arguments(tmp_path, capsys, argument):
    with pytest.raises(SystemExit):
        check_logs.main([str(tmp_path / "any.log"), "--allow-count-in", argument])
    assert "allow-count-in" in capsys.readouterr().err


def test_main_rejects_invalid_scoped_allow_argument(tmp_path, capsys):
    with pytest.raises(SystemExit):
        check_logs.main([str(tmp_path / "any.log"), "--allow-in", "missing-colon"])
    assert "--allow-in" in capsys.readouterr().err


def test_run_env_defaults_and_preserves_overrides(monkeypatch):
    monkeypatch.delenv("GODOT_MCP_RUNTIME", raising=False)
    monkeypatch.delenv("GREED_LOCALE", raising=False)
    monkeypatch.delenv("XDG_DATA_HOME", raising=False)
    env = pck.run_env()
    assert env["GODOT_MCP_RUNTIME"] == "0"
    assert env["GREED_LOCALE"] == "en"
    assert "XDG_DATA_HOME" not in env

    monkeypatch.setenv("GODOT_MCP_RUNTIME", "1")
    monkeypatch.setenv("GREED_LOCALE", "ru")
    monkeypatch.setenv("XDG_DATA_HOME", "/tmp/data")
    env = pck.run_env()
    assert env["GODOT_MCP_RUNTIME"] == "1"
    assert env["GREED_LOCALE"] == "ru"
    assert env["XDG_DATA_HOME"] == "/tmp/data"


def test_assert_log_clean_allows_host_diagnostics_and_rejects_faults(tmp_path):
    clean = _log(
        tmp_path,
        "clean.log",
        "Unable to load fontconfig, system font support is disabled.\nstarted\n",
    )
    pck.assert_log_clean(clean, "PCK inspection")

    faulty = _log(tmp_path, "faulty.log", "started\nSCRIPT ERROR: bad\n")
    with pytest.raises(pck.ExportCheckError, match="PCK inspection printed"):
        pck.assert_log_clean(faulty, "PCK inspection")

    engine_error = _log(tmp_path, "engine.log", "ERROR: not allowed\n")
    with pytest.raises(pck.ExportCheckError, match="PCK inspection printed"):
        pck.assert_log_clean(engine_error, "PCK inspection")


def _fake_godot(tmp_path: Path, script: str) -> Path:
    path = tmp_path / "fake-godot"
    path.write_text("#!/bin/sh\n" + script, encoding="utf-8")
    path.chmod(0o755)
    return path


def test_read_pck_paths_returns_listing_and_uses_godot_environment(
    tmp_path, monkeypatch
):
    fake = _fake_godot(
        tmp_path,
        'printf \'Godot Engine v4.7.2\\nPCK_PATHS ["res://a.txt","res://b.txt"]\\n\'\nexit 0\n',
    )
    monkeypatch.setenv("GODOT", str(fake))
    assert pck.read_pck_paths(tmp_path / "game.pck") == [
        "res://a.txt",
        "res://b.txt",
    ]


@pytest.mark.parametrize(
    "body,message",
    [
        ('printf "crash\\n"\nexit 1\n', "Godot could not inspect"),
        ('printf "Godot Engine v4.7.2\\n"\nexit 0\n', "Godot could not inspect"),
        (
            'printf \'PCK_PATHS []\\nPCK_PATHS []\\n\'\nexit 0\n',
            "Godot could not inspect",
        ),
        ('printf "PCK_PATHS not-json\\n"\nexit 0\n', "Invalid PCK path listing"),
        (
            'printf \'PCK_PATHS {"a": 1}\\n\'\nexit 0\n',
            "Invalid PCK path listing",
        ),
        (
            'printf \'PCK_PATHS ["res://a.txt"]\\nERROR: hidden\\n\'\nexit 0\n',
            "PCK inspection printed",
        ),
    ],
)
def test_read_pck_paths_rejects_invalid_output(tmp_path, monkeypatch, body, message):
    fake = _fake_godot(tmp_path, body)
    monkeypatch.setenv("GODOT", str(fake))
    with pytest.raises(pck.ExportCheckError, match=message):
        pck.read_pck_paths(tmp_path / "game.pck")
