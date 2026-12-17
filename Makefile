GHDL ?= ghdl
RTL = rtl/button_press.vhd rtl/electronic_password_lock.vhd
TB = tb_electronic_password_lock

.PHONY: test synth
test:
	mkdir -p build/sim
	$(GHDL) -c --std=08 --workdir=build/sim $(RTL) sim/$(TB).vhd \
		-r $(TB) --assert-level=error --vcd=build/lock.vcd

synth:
	mkdir -p build
	$(GHDL) --synth --std=08 $(RTL) -e electronic_password_lock > build/netlist.vhd
