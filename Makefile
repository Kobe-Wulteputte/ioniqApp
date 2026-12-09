# Makefile for IONIQ Control + Terminal (Gen5W_L 260128)
ROOTFS ?= $(HOME)/dev/ioniq6/hu-rootfs
QML_DIR ?= $(ROOTFS)/app/share/AppHomeScreen/qml_eco3.0
STANDBY_QML_DIR ?= $(ROOTFS)/app/share/AppStandbyClock/qml_eco3.0
STICK ?= /Volumes/IONIQ6
HOST ?= sinon@192.168.68.150
BUILD := build
STAGE := $(BUILD)/release/ioniqapp

.PHONY: all daemon termd icons qml release usb usb-uninstall update-ssh vm clean

all: release

$(BUILD):
	mkdir -p $(BUILD)

daemon: $(BUILD)
	zig cc -target x86_64-linux-musl -O2 -s -Wall -Wextra -static backend/ioniqappd.c -o $(BUILD)/ioniqappd

termd: $(BUILD)
	zig cc -target x86_64-linux-musl -O2 -s -Wall -Wextra -static backend/ioniqtermd.c -o $(BUILD)/ioniqtermd

icons: $(BUILD)
	python3 ui/gen_icon.py $(BUILD)/icon_ioniq_control.png
	python3 ui/gen_term_icon.py $(BUILD)/icon_ioniq_terminal.png

qml: $(BUILD)
	python3 patch/patch_qml.py "$(QML_DIR)" "$(BUILD)/qml_patched" "$(STANDBY_QML_DIR)"

release: daemon termd icons qml
	rm -rf $(STAGE)
	mkdir -p $(STAGE)/bin $(STAGE)/ui $(STAGE)/qml $(STAGE)/systemd
	cp $(BUILD)/ioniqappd $(STAGE)/bin/ioniqappd
	cp $(BUILD)/ioniqtermd $(STAGE)/bin/ioniqtermd
	cp backend/ioniqapp-ctl.sh $(STAGE)/bin/ioniqapp-ctl.sh
	cp backend/udhcpc.script $(STAGE)/bin/udhcpc.script
	cp systemd/ioniqapp-boot.sh $(STAGE)/bin/ioniqapp-boot.sh
	chmod 755 $(STAGE)/bin/*
	cp ui/IoniqControlApp.qml $(STAGE)/ui/
	cp ui/IoniqTerminalApp.qml $(STAGE)/ui/
	cp ui/TouchKeyboard.qml $(STAGE)/ui/
	cp $(BUILD)/icon_ioniq_control.png $(STAGE)/ui/
	cp $(BUILD)/icon_ioniq_terminal.png $(STAGE)/ui/
	cp $(BUILD)/qml_patched/QMenuPageNoDrag.qml $(STAGE)/qml/
	cp $(BUILD)/qml_patched/QHMI_HomeScreenMain_Advanced.qml $(STAGE)/qml/
	cp $(BUILD)/qml_patched/Screen_AppStandbyClock_Confirm_Profile.qml $(STAGE)/qml/
	cp $(BUILD)/qml_patched/Screen_AppStandbyClock_Confirm.qml $(STAGE)/qml/
	cp $(BUILD)/qml_patched/qml_stock.sha256 $(STAGE)/qml/
	cp systemd/ioniqapp.service $(STAGE)/systemd/
	( cd $(STAGE) && find bin ui qml systemd -type f | sort | xargs shasum -a 256 > SHA256SUMS )
	@echo "Release bundle ready in $(STAGE)"

usb: release
	./deploy/make_usb.sh "$(STICK)"

usb-uninstall:
	./deploy/make_usb.sh --uninstall "$(STICK)"

update-ssh: release
	./deploy/install_ssh.sh "$(HOST)"

vm: daemon termd icons
	./deploy/deploy_vm.sh --mock

clean:
	rm -rf $(BUILD)/ioniqappd $(BUILD)/ioniqtermd $(BUILD)/icon_*.png $(BUILD)/qml_patched $(BUILD)/release
