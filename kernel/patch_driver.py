# SPDX-License-Identifier: GPL-2.0-only
# Adapts the S24 Wi-Fi driver source to the OnePlus 11 kernel. usage: patch_driver.py <qcacld-3.0 folder>
import pathlib
import re
import sys

q = pathlib.Path(sys.argv[1])


def ed(rel, f):
    p = q / rel
    t = p.read_text()
    n = f(t)
    assert n != t, rel
    p.write_text(n)


def pcie(t):
    t, n = re.subn(r"[ \t]*case BUS_EVENT_PCI_LINK_RESUME_FAIL:\n(?:.*\n){2}", "", t)
    assert n == 1, n
    a = "cnss_reason = CNSS_REASON_FW_ASSERTION_FAIL;"
    assert a in t
    t = t.replace(a, "cnss_reason = CNSS_REASON_DEFAULT;")
    # cnss2 calls this through a uint32_t prototype; CFI checks the exact type
    t, n = re.subn(
        r"static void pld_pcie_uevent\(struct pci_dev \*pdev,\s*enum cnss_driver_status status\)",
        "static void pld_pcie_uevent(struct pci_dev *pdev, uint32_t status)",
        t,
    )
    assert n == 1, n
    return t


ed("core/pld/src/pld_pcie.c", pcie)
i = "#include <wlan_hdd_wondertap.h>\n"
ed(
    "core/hdd/src/wlan_hdd_wondertap.c",
    lambda t: t.replace(
        i, i + "const void *qca_s23_wonder_priv;\nEXPORT_SYMBOL_GPL(qca_s23_wonder_priv);\n", 1
    ),
)
ed(
    "core/hdd/src/wlan_hdd_main.c",
    lambda t: t.replace(
        "#ifndef NO_HDM_SUPPORT",
        "#define NO_HDM_SUPPORT 1 /* Samsung-only feature */\n/* Samsung status files. 0 = normal use; other values mean RF test mode, no power saving */\nstatic inline int cnss_sysfs_get_pm_info(void) { return 0; }\nstatic inline void cnss_sysfs_update_driver_status(int32_t s, void *v, void *ap) { }\n#ifndef NO_HDM_SUPPORT",
        1,
    ),
)
# The phone's own driver does not use IPA (hotspot offload); its functions differ from the S24's
ed(
    "configs/pineapple_gki_kiwi-v2_defconfig",
    lambda t: t.replace("CONFIG_IPA_OFFLOAD=y", "CONFIG_IPA_OFFLOAD=n").replace(
        "CONFIG_IPA_OPT_WIFI_DP=y", "CONFIG_IPA_OPT_WIFI_DP=n"
    ),
)
