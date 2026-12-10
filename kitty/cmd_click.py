"""Cmd-click for programs that grab the mouse (tmux, nvim).

If there is a link under the mouse, open it. Otherwise, send a ctrl-click
to the program. The mouse protocol has no bit for cmd, so the program cannot
see a cmd-click. nvim maps <C-LeftMouse> to a tag jump, which uses the LSP
through 'tagfunc' (the same as <C-]>).
"""

from kittens.tui.handler import result_handler
from kitty.fast_data_types import (
    GLFW_MOD_CONTROL,
    GLFW_MOUSE_BUTTON_LEFT,
    click_mouse_url,
    send_mouse_event,
)

# The MouseAction enum in kitty/mouse.c.
PRESS, RELEASE = 0, 1


def main(args: list[str]) -> None:
    pass


@result_handler(no_ui=True)
def handle_result(args: list[str], answer: None, target_window_id: int, boss) -> None:
    window = boss.window_id_map.get(target_window_id)
    if window is None:
        return
    if click_mouse_url(window.os_window_id, window.tab_id, window.id):
        return
    pos = window.current_mouse_position()
    if pos is None:
        return
    for action in (PRESS, RELEASE):
        send_mouse_event(
            window.screen,
            pos["cell_x"],
            pos["cell_y"],
            GLFW_MOUSE_BUTTON_LEFT,
            action,
            GLFW_MOD_CONTROL,
        )
