import os

from idiot_suite.core import addons, paths


def make_bundle(tmp, version="1.2.0"):
    b = tmp / "bundle"
    for name in paths.SUITE_ADDONS:
        d = b / name
        d.mkdir(parents=True)
        (d / f"{name}.toc").write_text(f"## Interface: 16001\n## Version: {version}\nCore.lua\n")
        (d / "Core.lua").write_text(f"-- {version}\n")
    (b / "IdiotCheck_Gear" / "GearWeights.lua").write_text("IdiotCheckGear_Weights = { chars = {} }\n")
    return str(b)


def test_real_bundle_has_every_addon():
    sts = addons.status("", addons.bundle_dir())
    assert all(st["bundled"] for st in sts), sts
    for name, files in addons.GENERATED.items():
        assert os.path.isfile(os.path.join(addons.bundle_dir(), name, files[0]))  # empty placeholders ship


def test_install_then_update_keeps_learned_files(tmp_path):
    wow = tmp_path / "_forever_"
    b1 = make_bundle(tmp_path / "v1", "1.0.0")
    assert [st["action"] for st in addons.status(str(wow), b1)] == ["install"] * 5
    res = addons.install_all(str(wow), bundle=b1)
    assert len(res) == 5 and all(v == "1.0.0" and not e for _, v, e in res)
    gear = wow / "Interface" / "AddOns" / "IdiotCheck_Gear"
    (gear / "GearWeights.lua").write_text("REAL WEIGHTS")          # written by the companion
    (gear / "notes.txt").write_text("mine")                         # something of yours
    (gear / "Old.lua").write_text("-- from an older version")

    b2 = make_bundle(tmp_path / "v2", "1.1.0")
    assert {st["action"] for st in addons.status(str(wow), b2)} == {"update"}
    # only_installed skips addons you don't have
    import shutil
    shutil.rmtree(wow / "Interface" / "AddOns" / "IdiotCheck_Range")
    res = addons.install_all(str(wow), only_installed=True, bundle=b2)
    assert len(res) == 4
    assert (gear / "Core.lua").read_text() == "-- 1.1.0\n"
    assert (gear / "GearWeights.lua").read_text() == "REAL WEIGHTS"
    assert (gear / "notes.txt").read_text() == "mine"
    assert addons.toc_version(str(gear), "IdiotCheck_Gear") == "1.1.0"
    assert not any(p.name.endswith((".isc-new", ".isc-old")) for p in (wow / "Interface" / "AddOns").iterdir())
    acts = {st["name"]: st["action"] for st in addons.status(str(wow), b2)}
    assert acts["IdiotCheck_Range"] == "install" and acts["IdiotCheck_Gear"] == "up to date"


def test_newer_installed_is_left_alone(tmp_path):
    wow = tmp_path / "_forever_"
    addons.install_all(str(wow), bundle=make_bundle(tmp_path / "v2", "2.0.0"))
    old = make_bundle(tmp_path / "v1", "1.9.9")
    assert {st["action"] for st in addons.status(str(wow), old)} == {"newer installed"}
    assert addons.install_all(str(wow), bundle=old) == []


def test_cli_addons(tmp_path, capsys):
    from idiot_suite import cli
    data = tmp_path / "data"
    wow = tmp_path / "_forever_"
    (wow / "Interface" / "AddOns").mkdir(parents=True)
    assert cli.main(["--data-dir", str(data), "set", "wow_dir", str(wow)]) in (0, None)
    assert cli.main(["--data-dir", str(data), "addons"]) == 0
    assert "Idiot Check - Gear" in capsys.readouterr().out
    assert cli.main(["--data-dir", str(data), "addons", "--install"]) == 0
    assert set(paths.installed_addons(str(wow))) == set(paths.SUITE_ADDONS)


def test_update_waits_while_a_learned_file_is_written(tmp_path):
    import threading
    wow = tmp_path / "_forever_"
    addons.install_all(str(wow), bundle=make_bundle(tmp_path / "v1", "1.0.0"))
    gear = wow / "Interface" / "AddOns" / "IdiotCheck_Gear"
    b2 = make_bundle(tmp_path / "v2", "1.1.0")
    t = threading.Thread(target=lambda: addons.install(str(wow), "IdiotCheck_Gear", b2))
    with addons.LOCK:                                                # a module is writing its file
        t.start()
        t.join(0.3)
        assert t.is_alive() and addons.toc_version(str(gear), "IdiotCheck_Gear") == "1.0.0"
        (gear / "GearWeights.lua").write_text("JUST LEARNED")
    t.join(10)
    assert addons.toc_version(str(gear), "IdiotCheck_Gear") == "1.1.0"
    assert (gear / "GearWeights.lua").read_text() == "JUST LEARNED"
