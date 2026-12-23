"""Runs long work (forecasts, imports) in its own lower-priority process: pages stay fast, and all
its memory is given back when it ends. The same in Docker and in the Windows app."""

import logging
import os
import subprocess
import sys
from importlib import import_module
from pathlib import Path

APP_FOLDER = Path(__file__).resolve().parent.parent  # where `python -m app...` works
LOWER_PRIORITY = 10  # pages, at normal priority, get the processor first
JOB_FLAG = "--job"
JOBS = {"forecast": "app.forecast.run", "import": "app.imports.jobs"}  # each has run_job(*args)


def job_command(job: str, *args: str) -> list[str]:
    # In the Windows app sys.executable is AutoStock.exe, not Python: it doesn't know "-m" and would open a window.
    if getattr(sys, "frozen", False):
        return [sys.executable, JOB_FLAG, job, *args]
    return [sys.executable, "-m", "app.background", job, *args]


def run_apart(job: str, *args: str) -> int:
    """Waits for the job to finish. Anything but 0: it was stopped, or failed before it could record why."""
    windows_only = getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0) | getattr(subprocess, "CREATE_NO_WINDOW", 0)
    return subprocess.run(job_command(job, *args), cwd=APP_FOLDER, creationflags=windows_only).returncode


def run_job(job: str, *args: str) -> None:
    """Inside the new process."""
    if hasattr(os, "nice"):  # not on Windows, where run_apart already asked for a lower priority
        os.nice(LOWER_PRIORITY)
    import_module(JOBS[job]).run_job(*args)


if __name__ == "__main__":  # started by run_apart
    logging.basicConfig(level=logging.INFO)
    run_job(*sys.argv[1:])
