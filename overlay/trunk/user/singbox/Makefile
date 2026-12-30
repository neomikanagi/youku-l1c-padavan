# The binary comes from scripts/build-singbox.sh; Padavan's toolchain has no Go.
all:
	@[ -s sing-box ] || { echo "user/singbox/sing-box is missing"; exit 1; }

clean:

romfs:
	$(ROMFSINST) -p +x sing-box /usr/bin/sing-box
	$(ROMFSINST) -p +x singbox.sh /usr/bin/singbox.sh
	$(ROMFSINST) config.json /usr/share/storage/singbox/config.json
