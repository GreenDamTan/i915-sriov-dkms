# SPDX-License-Identifier: GPL-2.0
# Only wrap individual driver objects. Leave host tools, shared display
# objects with per-file module names and compiler feature tests alone.
ifeq ($(CONFIG_CC_IS_GCC),y)
pch_dir := $(obj)/ipch
pch_wrapper := $(src)/../pch-cc.sh
pch_objects := $(addprefix $(obj)/,$(filter-out i915-display/%,$($(pch_module)-y)))

# Never reuse a PCH across make invocations, even with identical flags.
# Headers and compiler binaries may have changed under the same path.
$(pch_dir)/ready: FORCE
	@mkdir -p $(@D)
	@rm -f $(@D)/*/pch.h.gch $(@D)/*/pch.h.failed
	@touch $@

$(pch_objects): private CC := bash $(pch_wrapper) $(pch_dir) $(CC)
$(pch_objects): $(pch_wrapper) | $(pch_dir)/ready
endif
