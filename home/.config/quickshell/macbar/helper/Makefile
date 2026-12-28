all: dwl-state iwd-wifi paste-key screen-power system-sounds
dwl-state: dwl-state.c dwl-ipc-unstable-v2-protocol.c dwl-ipc-unstable-v2-client-protocol.h wlr-screencopy-unstable-v1-protocol.c wlr-screencopy-unstable-v1-client-protocol.h wlr-virtual-pointer-unstable-v1-protocol.c wlr-virtual-pointer-unstable-v1-client-protocol.h
	$(CC) -O2 -Wall -Wextra -o $@ dwl-state.c dwl-ipc-unstable-v2-protocol.c wlr-screencopy-unstable-v1-protocol.c wlr-virtual-pointer-unstable-v1-protocol.c -lwayland-client
iwd-wifi: iwd-wifi.c
	$(CC) -O2 -Wall -Wextra -o $@ iwd-wifi.c -lsystemd
paste-key: paste-key.c virtual-keyboard-unstable-v1-protocol.c virtual-keyboard-unstable-v1-client-protocol.h
	$(CC) -O2 -Wall -Wextra -o $@ paste-key.c virtual-keyboard-unstable-v1-protocol.c -lwayland-client -lxkbcommon
screen-power: screen-power.c wlr-output-power-management-unstable-v1-protocol.c wlr-output-power-management-unstable-v1-client-protocol.h
	$(CC) -O2 -Wall -Wextra -o $@ screen-power.c wlr-output-power-management-unstable-v1-protocol.c -lwayland-client
system-sounds: system-sounds.c
	$(CC) -O2 -Wall -Wextra -Wno-unused-parameter -o $@ system-sounds.c -lpulse
%-client-protocol.h: %.xml
	wayland-scanner client-header $< $@
%-protocol.c: %.xml
	wayland-scanner private-code $< $@
install: all
	install -m755 dwl-state iwd-wifi paste-key screen-power system-sounds $(HOME)/.local/bin/
