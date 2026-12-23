"""Long work starts in its own process, in Docker and in the Windows app."""

import sys

from app import background, desktop
from app.imports import jobs


def test_python_starts_the_job_as_a_module():
    assert background.job_command("import", "42", "check") == [sys.executable, "-m", "app.background", "import", "42", "check"]


def test_the_windows_app_starts_itself_with_the_job_flag(monkeypatch):
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", "AutoStock.exe")
    assert background.job_command("forecast", "42", "manual") == ["AutoStock.exe", "--job", "forecast", "42", "manual"]


def test_the_windows_app_runs_the_job_and_opens_no_window(monkeypatch, tmp_path):
    ran = []
    monkeypatch.setenv("AUTOSTOCK_DATA", str(tmp_path))
    monkeypatch.setattr(sys, "argv", ["AutoStock.exe", "--job", "import", "42", "check"])
    monkeypatch.setattr(desktop, "write_logs_to_file", lambda file_name: None)
    monkeypatch.setattr(desktop, "open_window", lambda: ran.append("window"))
    monkeypatch.setattr(background, "run_job", lambda *args: ran.append(args))
    desktop.main()
    assert ran == [("import", "42", "check")]


def test_an_import_works_where_proc_does_not_exist(monkeypatch):
    monkeypatch.setattr(jobs.Path, "is_file", lambda self: False)
    assert jobs._peak_memory() == "unknown memory"


def test_every_job_can_be_run():
    for module in background.JOBS.values():
        assert callable(background.import_module(module).run_job)
