"""Run FreeRDP with private stdin and verify that the session activated."""

import os
import re
import signal
import subprocess
import sys


ACTIVATION = re.compile(
    rb"\[DEBUG\]\[com\.freerdp\.core\.rdp\].*"
    rb"CONNECTION_STATE_FINALIZATION_CLIENT_FONT_MAP --> CONNECTION_STATE_ACTIVE$"
)
WINDOW_CLOSED = re.compile(rb"\[TRACE\]\[com\.freerdp\.client\.x11\].*Main window closed$")
DISCONNECTS = {2, 11, 12}
SESSION_ENDINGS = {0, 3, 5} | DISCONNECTS
CANCELLED = 145  # XF_EXIT_CONNECT_CANCELLED
# Private results interpreted by windows_vm_rdp_session.
ACTIVE_CONNECTION_LOST = 200
REMOTE_DISCONNECT = 201
ACTIVE_ERROR_AFTER_WINDOW_CLOSE = 202
ACTIVE_ZERO_WITHOUT_WINDOW_CLOSE = 203
SIGNALS = (signal.SIGHUP, signal.SIGINT, signal.SIGTERM)


def main(client):
    child = None
    interrupted = False

    def cancel(_signum, _frame):
        nonlocal interrupted
        interrupted = True
        if child is not None:
            child.kill()

    for signum in SIGNALS:
        signal.signal(signum, cancel)

    # WinPR needs these filters in the environment to log core activation.
    env = dict(
        os.environ,
        WLOG_APPENDER="CONSOLE",
        WLOG_LEVEL="OFF",
        WLOG_FILTER="com.freerdp.core.rdp:DEBUG,com.freerdp.client.x11:TRACE",
    )
    env.pop("WLOG_PREFIX", None)
    try:
        # Let the client retain the session lock even if its launcher dies.
        # The CLI resolves the client under the current user's PATH before use.
        with subprocess.Popen(  # noqa: S603
            [client, "/args-from:stdin"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            env=env, pass_fds=(9,),
        ) as child:
            if interrupted:
                child.kill()
            activated = False
            window_closed = False
            for line in child.stdout:
                line = line.rstrip()
                if ACTIVATION.search(line):
                    activated = True
                elif activated and WINDOW_CLOSED.search(line):
                    window_closed = True
            status = child.wait()
    except OSError:
        return 127

    if interrupted or -status in SIGNALS:
        return CANCELLED
    if status < 0:
        return 1
    if status in SESSION_ENDINGS:
        if not activated:
            return 1
        if status in DISCONNECTS and not window_closed:
            return REMOTE_DISCONNECT
        # X11 can also return 0 after a lost connection.
        if status == 0 and not window_closed:
            return ACTIVE_ZERO_WITHOUT_WINDOW_CLOSE
        return status
    elif status in {127, 132, 134, CANCELLED, 154}:
        return status
    if not activated:
        return 1
    return ACTIVE_ERROR_AFTER_WINDOW_CLOSE if window_closed else ACTIVE_CONNECTION_LOST


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1]))
