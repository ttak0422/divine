"""Exercise a real embedded UI and the strict launcher with the same bundle."""

import logging
import os
import subprocess
import sys

import pynvim


logging.getLogger("pynvim").setLevel(logging.CRITICAL)
init, launcher = sys.argv[1:]
cause = "fixture failed to open stdout"


def check_ui(failing):
    # --embed waits for this UI before running init. No terminal is attached.
    editor = pynvim.attach("child", argv=["nvim", "--embed", "-n", "-i", "NONE", "-u", init])
    try:
        editor.ui_attach(100, 32, rgb=True, ext_messages=True)
        if failing:
            # Acknowledge Neovim's hit-enter prompt after E5113.
            editor.input("\r")
        assert editor.exec_lua("return vim.uv.guess_handle(1) ~= 'tty'")
        assert editor.vars["divine_started"]
        assert editor.vars.get("divine_finished", False) != failing
        editor.exec_lua("vim.v.errmsg = ''")
        status = editor.exec_lua("return require('divine').startup_status()")
        assert len(status["units"]) == 1, status
        if not failing:
            assert status["state"] == "ready" and "failure" not in status
            assert editor.exec_lua("return require('divine').assert_startup()")
            return
        failure = status["failure"]
        assert status["state"] == "failed" and failure["phase"] == "config", status
        assert status["units"] == {failure["unit"]: "failed"}
        assert failure["unit"] in failure["message"]
        assert cause in failure["message"] and "stack traceback:" in failure["message"]
        try:
            editor.exec_lua("require('divine').assert_startup()")
        except pynvim.api.common.NvimError as exc:
            assert cause in str(exc), exc
        else:
            raise AssertionError("the embedded check missed a failed initialization")
    finally:
        try:
            editor.command("qa!")
        except (EOFError, OSError):
            pass
        editor.close()


for failing in (False, True):
    os.environ["DIVINE_TEST_FAIL"] = "1" if failing else "0"
    check_ui(failing)
    # Even a check that only requests qa! must fail for the original cause.
    result = subprocess.run(
        [launcher, "--headless", "-n", "-i", "NONE", "-c", "qa!"],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10,
    )
    if failing:
        assert result.returncode == 1 and cause in result.stderr, result
        assert "failed during config" in result.stderr, result
    else:
        assert result.returncode == 0 and not result.stderr, result
