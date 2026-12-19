"""Run the source-built player, plus optional replay with the exact packaged CB engine."""
import argparse
import io
import json
import re
from pathlib import Path
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from bench.sdk_status import FORMAT
from bench.existing import literals, lua51, lua54, runtime
from tools import build_player as player, player_font
from tools import build_cb07 as cb
from check_cb07 import effects, fixture


def read(name):
    return (ROOT / "tests/player" / (name + ".lua")).read_text("utf8")


MOCK = literals(ROOT / "test_wb14.py", {"MOCK_HEADER", "TESTS", "HOSTED_ENGINE_STUB"})
TICK, MARK, _ = MOCK["TESTS"].partition("-- 1. Bootstrap")
assert MARK
STUB = MOCK["HOSTED_ENGINE_STUB"].split('package.loaded["wb14.wp09_engine"] = ', 1)[1]
assert "wp03" not in STUB
STUB = ('local e=' + STUB + '\ne.wb14=_G.WB14_HOST;e.player_version=e.wb14.VERSION;e.player_build=e.wb14.PLAYER_BUILD;e.alive=true\n'
        'e.wb14_effect_bridge=e.wb14.arm_events\n'
        'local function no()return false end\n'
        'e.driver115={key_confirm=no,begin_draw=no,step_draw=no,cancel_draw=no,can_settle=no,'
        'controller_changed=no,offer=no,cancel_receipt=no,owns_receipt=no,can_queue=no,blocks_fallback=no};return e')
PLAYER_SETUP = fixture("setup.lua").replace("Ascendance-1.15", "Ascendance-1.20")
BOOT, SEP, _ = PLAYER_SETUP.partition("local function observer()")
assert SEP


def arm_setup(provider):
    if provider == "present":
        return PLAYER_SETUP
    start = BOOT.replace("not mod.weapons[3].engine", "not mod.weapons[3]")
    _, _, tail = PLAYER_SETUP.partition("observer()\nswitch(10)")
    assert tail
    return start + "switch(10)" + tail


MODEL, SEP, CASES = fixture("model.lua").partition("-- MODEL CASES")
assert SEP
# g_twice swaps the complete reflection API for names. The single
# registration now belongs to the player, so expose the same mock there.
DRIVER = fixture("driver.lua").replace("sdk.find_type_definition=function(t)return t end",
                                       "mod.bind_method=cb.bind_method\n        sdk.find_type_definition=function(t)return t end")
assert DRIVER.count("mod.bind_method=cb.bind_method") == 1
DRAW_BASE, SEP, _ = DRIVER.partition('if cb_case=="sword" or cb_case=="axe" then')
assert SEP and "local function confirm_driver()" in DRAW_BASE
DRAW_MODES = ("stowed draw_hold draw_sample draw_restart draw_repeat draw_nested draw_axe "
              "draw_empty draw_error draw_reject draw_sample_timeout draw_timeout draw_expire draw_skipped "
              "draw_interrupt draw_pause draw_tent draw_disabled draw_conflict draw_dodge draw_g draw_menu "
              "draw_dead draw_swap draw_epoch draw_other draw_release draw_block draw_serial bad_pose "
              "draw_stale_pose wrong_mode not_drawn attack_reject settle_epoch settle_area "
              "draw_lag draw_late draw_rebind draw_map_lost draw_leaving draw_off draw_unready "
              "draw_sword_off draw_guard draw_new_host draw_attack draw_motion_stop "
              "stale_start dead_start stale_idle stale_id dead_action dead_ctrl foreign_body").split()


def case(lib, host, engine, first, mode, test, setup=None, before="", **params):
    lua = runtime(lib)
    g = lua.globals()
    g.cb_case = g.failure_case = g.player_case = mode
    for k, v in params.items():
        g[k] = v
    header = MOCK["MOCK_HEADER"].replace("local wpType=10", f"local wpType={first}")
    lua.execute("package.preload['wb14.wp09_engine']=function(...)\n" + (engine or STUB) + "\nend")
    # Keep REFramework callbacks in the same Lua state, but separate runtime
    # and mock locals exactly like an installed autorun file.
    g.load_player = lua.execute("return function()\n" + host + "\nend", name="@player/host.lua")
    code = "\n".join((header, read("references"), before, "local mod=load_player()", TICK,
                      PLAYER_SETUP if setup is None else setup, test))
    try:
        lua.execute(code, name="@player/" + mode + ".lua")
    except Exception as exc:
        print("FAILED", lua.lua_implementation, first, mode, params)
        for number in re.findall(r"player/[\w_]+\.lua:(\d+)", str(exc))[:3]:
            if int(number) <= len(code.splitlines()):
                print(number, code.splitlines()[int(number)-1])
        raise


def loader_cases(lib, host, engine=None):
    """Use Lua's actual file searcher, separately from the preloaded battle fixtures."""
    scenarios = [
        ("01427", 9, None), ("01428", 9, None), ("01427", 3, None), ("01427", 10, None),
        ("cancel", 9, None), ("missing", 9, "reframework/autorun/wb14/wp09_engine.lua"),
        ("syntax", 9, "Lua search failed"), ("throws", 9, "engine fixture failure"),
    ]
    if lib is lua54:
        scenarios.append(("shadow", 9, "another file shadows"))
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        for i, (mode, first, failure) in enumerate(scenarios):
            game = root/str(i)
            file = game/cb.CB
            file.parent.mkdir(parents=True)
            path = (game/"reframework/autorun/?.lua").as_posix()
            base = (game/"?.lua").as_posix()
            body = engine or STUB
            if mode == "shadow":
                other = game/"wb14/wp09_engine.lua"
                other.parent.mkdir()
                other.write_text("shadow_executed=true;return {}", "utf8")
            if mode == "throws":
                body = 'error("engine fixture failure")'
            if mode == "syntax":
                body = "return function ("
            if mode != "missing":
                file.write_bytes(("load_calls=load_calls+1\n"+body).encode("utf8"))
            rt = runtime(lib)
            g = rt.globals()
            g.load_calls, g.start_weapon, g.expected_failure = 0, first, failure
            g.cb_case = g.player_case = g.failure_case = mode
            g.expected_build = player.PLAYER_BUILD
            g.initial = base+";"+path
            g.after_path = g.initial if mode == "01428" else base
            rt.execute("package.path=initial")
            g.load_player = rt.execute("return function()\n"+host+"\nend", name="@"+str(game/cb.MAIN))
            header = MOCK["MOCK_HEADER"].replace("local wpType=10", f"local wpType={first}")
            rt.execute("\n".join((header, read("references"), "local mod", TICK, read("loader"))),
                       name="@player/loader-"+mode+".lua")
    print("PASS", lib.__name__, len(scenarios), "deferred file loads", "real engine" if engine else "test bridge")


def replay(lib, host, engine):
    modes = ["hud", "missing", "foreign", "catalog", "no_selector"]
    if engine:
        modes.extend("sword axe invalid reject switch replay ignition".split())
        modes.extend("g_sword g_axe g_stowed g_hold g_twice g_empty g_zero_layers g_no_draw g_tent g_disabled "
                     "g_expire g_stale g_swap g_lost g_reject g_shrink g_late_block g_miss g_pause".split())
    faults = "normal setter race reload observer draw takeover charge".split()
    # Test provider arbitration directly during loss of the SDK or competing
    # global. Whole-host shutdown for the same conditions is checked separately.
    checks = CASES.replace("local function advance() tick(4,.1) end", """
        local function advance()
            if not sdk.is_managed_object or _G.WildsBracer_Wp09 or _G.WildsBracer_Wp10 then
                model.sync(now,mod.presentation.active_state())
            else tick(4,.1) end
        end""")
    model = MODEL + """
        keyState[71]=true;tick(5,.016);keyState[71]=false;tick(1,.016)
        assert(b.is_active() and s.serial==1 and s.reserve==400)
        tick(1,.016) -- model requires two matching samples after pose confirmation
    """ + checks
    total = 0
    for first in (9, 10, 3):
        if engine:
            for mode in DRAW_MODES:
                case(lib, host, engine, first, mode, DRAW_BASE + read("wp09_draw"))
                total += 1
        for mode in modes + faults + (["boot"] if first == 9 else []):
            case(lib, host, engine, first, mode, model if mode in faults else DRIVER,
                 BOOT if mode == "boot" else None)
            total += 1
    print("PASS", runtime(lib).lua_implementation, total, "CB07 replays", "packaged engine" if engine else "host bridge")


def font_cases(lib, host, engine):
    required = set(range(32, 127)) | {ord(c) for c in host + (engine or "") if ord(c) >= 128}
    pages = []

    def page(text):
        assert "\ufffd" not in text and "? +" not in text
        assert not re.search(r"[\u4e00-\u9fff]\?|\?[\u4e00-\u9fff]", text)
        pages.append({ord(c) for c in text if c.isprintable()})

    def atlas(name, size, ranges):
        assert name == Path(player_font.FONT).name and size == 24
        values = [ranges[i] for i in range(1, len(ranges)+1)]
        assert values[-1] == 0 and len(values) % 2 == 1
        declared = set()
        for i in range(0, len(values)-1, 2):
            lo, hi = values[i:i+2]
            assert 0 < lo <= hi < 0xffff and (i == 0 or values[i-1] < lo)
            declared.update(range(lo, hi+1))
        missing = (required.union(*pages)) - declared
        assert not missing, "".join(map(chr, sorted(missing)))

    for first in (3, 9, 10):
        case(lib, host, engine, first, "default_font", read("ui_font"), BOOT,
             verify_atlas=atlas, verify_page=page)
    assert len(pages) == 36
    print("PASS", runtime(lib).lua_implementation, "36 zh/en menu views,", len(required), "atlas codepoints")


def player_cases(lib, host, engine, *, build=player.PLAYER_BUILD):
    font_cases(lib, host, engine)
    total = 0
    for first in (3, 9, 10):
        case(lib, host, engine, first, "settings", read("menu"), BOOT, expected_version=FORMAT,
             expected_build=build)
        case(lib, host, engine, first, "preferences", read("preferences"), BOOT, """
            local prefsFile="wb14_native2_animation.json"
            local loads,writes=0,0
            local readJSON,saveJSON=json.load_file,json.dump_file
            json.load_file=function(file)
                if file~=prefsFile then return readJSON(file) end
                loads=loads+1
                return {wp10="common",wp02="common",wp00="bogus"}
            end
            json.dump_file=function(file,data)
                if file~=prefsFile then return saveJSON(file,data) end
                writes=writes+1
                assert(data.wp02=="common" and not data.wp00 and not data.wp10)
                return true
            end
        """)
        total += 2
        for old, current in [(None, None), (1, None), (2, None), (3, None), (3, 1), (1, 2),
                             (1, 3), (2, 1.5), (2, "1")]:
            case(lib, host, engine, first, "dodge", read("dodge"), BOOT, legacy_scope=old, player_scope=current)
            total += 1
    for mode in ("stowed drawn restart ordinary empty rejected timeout swap interrupt dodge tent disabled "
                 "menu no_layer carrier_timeout carrier_rejected no_pose stale").split():
        case(lib, host, engine, 10, mode, read("glaive"), BOOT)
        total += 1
    for mode in "holstered drawn no_stock reject stale_pose switch pause lost_layer disabled".split():
        case(lib, host, engine, 10, mode, read("gesture"), BOOT)
        total += 1
    for mode in ("normal own switch native refuse restore_fail resume yield_recover lost_at_end late declared visible alien dead lost_parent layers "
                 "no_clip foreign_clip shrink reject_clip swap takeover expired replaced restart interrupt last_claim "
                 "dead_has_motion dead_in_layer revoke_motion").split():
        case(lib, host, engine, 10, mode, MODEL + read("animation"))
        total += 1
    for mode in ("list array bindings audio_bank audio_template audio_row audio_live audio_dead audio_foreign").split():
        case(lib, host, engine, 10, mode, read("collections"))
        total += 1
    for mode in ("stale_hit dead_hit dead_handling mid_clone invalid_check live_hit stale_cond swap_back "
                 "stale_command mid_command stale_visual stale_extract stale_offset").split():
        case(lib, host, engine, 10, mode, read("hooks"))
        total += 1
    for mode in ("layer_bounds lost_layer lost_body no_sdk no_master other override duplicate carry reset hit stale_gui "
                 "stale_instance wrong_gui bad_view hud_only catalog_guard nan status bank_shrink bank_resize "
                 "bank_dead bank_recovered bank_setup bank_write bank_foreign bank_rollback fresh_report").split():
        case(lib, host, engine, 10, mode, read("safety"))
        total += 1
    print("PASS", runtime(lib).lua_implementation, total, "player cases", "packaged engine" if engine else "host bridge")


def cue_fixture():
    # Use the same poison-on-stale-use objects as the CB07 effects suite,
    # with real player boot, hunter, sound manager and registered hooks.
    mock = fixture("effect.lua")
    checks = mock[mock.index("local plays,"):mock.index("sdk={is_managed_object=")]
    checks = checks.replace("os.clock=function()return now end", "")
    checks = checks.replace("    function o:add_ref()", """
    function o:get_address() check(not self.dead);return self.id end
    function o:get_type_definition()
        check(not self.dead);return {get_full_name=function()return self.kind end}
    end
    function o:add_ref()""")
    resource = mock[mock.index("function sdk.create_resource"):mock.index("ValueType={new=")]
    # A hunter change now drops the last motion holder. Delegate only the
    # subsequent bank reload to the motion mock, retaining every FX guard.
    resource = "local motionResource=sdk.create_resource\n" + resource.replace(
        "function sdk.create_resource(k,path)",
        'function sdk.create_resource(k,path)\n    if k=="via.motion.MotionBankResource" then return motionResource(k,path) end')
    return MODEL + "\nlocal nextid,scenario=5000,player_case\n" + checks + resource + read("wp10_cues")


def cue_cases(lib, host, engine):
    modes = ("ignite holstered z stowed_z restart ordinary submit_error spiral_submit_error effect_callback_error empty reject no_pose switch tent paused "
             "expiry claim manual_yield late_claim foreign_user native missing_joint missing_cog bad_joint path slot "
             "shrink foreign copy loading timeout fx_list fx_slot_set fx_slot_get fx_count "
             "dead_provider takeover model visible alien changed_arm muted arm_off model_off "
             "owns_audio owns_effect delayed late_bank hook_fail no_method stale_hook switch_hook "
             "maintain_error audio_check_error audio_play_error "
             "shield_first glaive_first dead_clone stale_clone replaced_sound reacquire reset revoked toggle").split()
    test = cue_fixture()
    for mode in modes:
        case(lib, host, engine, 10, mode, test, BOOT)
    advancing = ("ignite", "z", "stowed_z", "expiry", "restart", "ordinary", "delayed", "late_bank", "switch")
    for mode in advancing:
        case(lib, host, engine, 10, mode, test, BOOT, cue_clock="advancing")
    case(lib, host, engine, 10, "z", test, BOOT, cue_clock="rollback")
    print("PASS", runtime(lib).lua_implementation, len(modes)+len(advancing)+1, "IG audio and effects",
          "packaged engine" if engine else "host bridge")


def driver_cases(lib, host, engine):
    total = 0
    for mode in ("same late long_sword no_z partial one lmb rmb mouse5 shift remapped pad pad_b other disabled "
                 "pause tent menu capture release rebind conflict layout sealed unknown dead missing same_stream "
                 "lost_key reset new_owner mid_switch mid_mouse mid_generation dead_key replaced mid_input alias").split():
        before = 'enumVals["app.PlayerKey.PAD.ATTACK_SP_B"]=4' if mode == "layout" else ""
        case(lib, host, engine, 3 if mode == "long_sword" else 10, mode, read("driver_input"), BOOT, before)
        total += 1
    for mode in ("cadence", "retail", "drawn", "rebound", "deferred", "interrupted"):
        case(lib, host, engine, 10, mode, read("wp10_driver_lock"), BOOT)
        total += 1
    if engine:
        # The original fixture immediately ends the attack after confirming payment.
        finish = "    control.session=nil\nend\n"
        assert DRAW_BASE.endswith(finish)
        opening = DRAW_BASE.removesuffix(finish) + "end\n"
        for mode in ("sword", "axe"):
            case(lib, host, engine, 9, mode, opening + read("wp09_driver_lock"))
            total += 1
    for timing in ("same", "late", "tap"):
        for mode in ("stowed empty dodge mouse pad guard carrier_timeout rejected key_changed key_off key_conflict "
                     "first_mouse first_pad first_dodge"
                     if timing == "same" else "stowed").split():
            case(lib, host, engine, 10, mode, read("glaive"), BOOT, echo_case=timing)
            total += 1
        if engine:
            for mode in ("stowed draw_motion_stop draw_axe draw_empty draw_dodge draw_mouse draw_pad draw_special "
                         "draw_reject draw_sample" if timing == "same" else "stowed draw_motion_stop draw_axe").split():
                case(lib, host, engine, 9, mode, DRAW_BASE + read("wp09_draw"), echo_case=timing)
                total += 1
    if engine:
        for source in (5, 7, 36):
            modes = ("empty unavailable mouse pad forced redirect foreign layer motion pose different rebind "
                     "disabled swap no_z partial").split()
            if source in (5, 36):
                modes.extend(("legal", "refused"))
            else:
                modes.append("closed")
            for mode in modes:
                case(lib, host, engine, 9, mode, DRAW_BASE + read("wp09_input"), source_index=source)
                total += 1
    print("PASS", runtime(lib).lua_implementation, total, "Z input cases", "packaged engine" if engine else "host bridge")


def handoff_cases(lib, host, engine):
    if engine:
        # The original rc.2 host lacks the new reference checks. Reject this
        # combination before installing any callback, even with a matching tag.
        rt = runtime(lib)
        rt.globals().sidecar = rt.execute("return function()\n" + engine + "\nend")
        rt.globals().old_version = player.VERSION
        rt.execute("""
            WB14_HOST={VERSION=old_version, checked_layer=function()end,
                checked_item=function()end, input_weapon_is_current=function()return true end}
            local ok,err=pcall(sidecar)
            assert(not ok and tostring(err):find("WB14 L0 player mismatch",1,true))
            WB14_HOST.player_attached=function()return true end
            WB14_HOST.weapon_sdk={version=old_version}
            ok,err=pcall(sidecar)
            assert(not ok and tostring(err):find("WB14 L0 player mismatch",1,true))
            WB14_HOST.driver_input={shield=function()end}
            ok,err=pcall(sidecar)
            assert(not ok and tostring(err):find("WB14 L0 player mismatch",1,true))
            WB14_HOST.arm_events={bind_cb=function()end}
            WB14_HOST.PLAYER_BUILD="previous-build"
            ok,err=pcall(sidecar)
            assert(not ok and tostring(err):find("WB14 L0 player mismatch",1,true))
        """)
        print("PASS", rt.lua_implementation, "packaged engine rejects pre-handoff host")
    modes = ("foreign_claim legacy_claim foreign_mid_release transient_claim repeat_claim read_dies "
             "invalid_layer late_dead late_switch late_claim controller teardown_redirect teardown_abort "
             "ctrl_during_read paused_unreadable tent_unknown during_activation cycle unknown_bridge "
             "stale_callback nested_sync cleanup_throw activate_throw damage_throw "
             "controller_ig controller_cb controller_ls invalid_claim activate_reject rollback_throw "
             "expired_arm expired_ability expired_slinger").split()
    if engine:
        modes.append("stale_ticket")
    for mode in modes:
        case(lib, host, engine, 10, mode, MODEL + read("handoff"))
    if not engine:
        # Replay every CB07 effect test against the exact guarded block in the
        # player, then inject failures that the standalone source cannot handle.
        block = player.player_effects(player.source("boost/wp09_fx115"))
        assert host.count(block) == 1
        effects(lib, block, ("fx_list", "fx_slot_set", "fx_slot_get", "fx_container", "fx_slot_changed",
                             "fx_provider", "fx_takeover", "fx_count", "fx_ability"))
    print("PASS", runtime(lib).lua_implementation, len(modes), "handoff cases", "packaged engine" if engine else "host bridge")


def verify_update(donor, output, manifest):
    """Replay the complete before/update/restore transaction in memory."""
    from fontTools.ttLib import TTFont
    update, = [name for name in manifest["packages"] if name.endswith("-HUD02-update.zip")]
    targets = {player.MAIN, player.ENGINE, player_font.FONT}
    assert set(manifest["before"]) == set(manifest["after"]) == targets
    with zipfile.ZipFile(donor) as base, zipfile.ZipFile(output/update) as patch:
        previous = {name: base.read(name) for name in targets}
        current = previous.copy()
        assert cb.hashes(current) == manifest["before"]
        assert sorted(patch.namelist()) == sorted(targets)
        current.update({name: patch.read(name) for name in targets})
        assert cb.hashes(current) == manifest["after"]
        assert all(manifest["after"][k] == manifest["files"][k] for k in targets)
        assert all(previous[k] != current[k] for k in targets)
        assert cb.sha(base.read("reframework/fonts/WB14UI-OFL.txt")) == manifest["files"]["reframework/fonts/WB14UI-OFL.txt"]
        with TTFont(io.BytesIO(previous[player_font.FONT])) as old, TTFont(io.BytesIO(current[player_font.FONT])) as font:
            cmap = font.getBestCmap()
            required = set(range(32, 127)) | set(old.getBestCmap())
            for key in (player.MAIN, player.ENGINE):
                required.update(ord(c) for c in current[key].decode() if ord(c) >= 128)
            assert required.issubset(cmap) and "fvar" not in font
            for cp in required - {32}:
                name = cmap[cp]
                assert name != ".notdef" and font["glyf"][name].numberOfContours != 0, hex(cp)
            print("PASS static UI font", len(cmap), "codepoints, complete glyph outlines and OFL")
        current.update(previous)
        assert cb.hashes(current) == manifest["before"]
    print("PASS HUD02 in-memory update and restore, exact script pair and font")


def integration(path, original):
    with tempfile.TemporaryDirectory() as folder:
        output = player.make(path, original, Path(folder))
        assert output == player.make(path, original, Path(folder))
        manifest = json.loads((output / player.MANIFEST).read_bytes())
        assert manifest["player_build"] == player.PLAYER_BUILD and manifest["version"] == player.VERSION
        for name, digest in manifest["packages"].items():
            data = (output / name).read_bytes()
            assert cb.sha(data) == digest
            with zipfile.ZipFile(io.BytesIO(data)) as archive:
                names = archive.namelist()
                hashes = manifest["after"] if "update" in name else manifest["files"]
                assert names == sorted(hashes)
                assert all(cb.sha(archive.read(n)) == hashes[n] for n in names)
                assert not any(n.startswith("reframework/images/WB14_HUD/") or
                               n.lower().endswith((".dll", ".pak", ".toml", ".json", "gauntlet.pfb.18")) for n in names)
                assert archive.read(cb.MAIN) == player.host()
                assert {n for n in names if n.endswith(".lua")} == {cb.MAIN, cb.CB}
                assert all(cb.sha(archive.read(n)) == h for n, h in manifest["after"].items())
                engine = archive.read(cb.CB).decode()
        verify_update(path, output, manifest)
        print("PASS reproducible player and HUD02 update", manifest["packages"])
        loader_cases(lua54, player.host().decode(), engine)
        replay(lua54, player.host().decode(), engine)
        player_cases(lua54, player.host().decode(), engine)
        cue_cases(lua54, player.host().decode(), engine)
        driver_cases(lua54, player.host().decode(), engine)
        handoff_cases(lua54, player.host().decode(), engine)
        for mode in ("close_on_switch", "close_on_start", "cache_replaced", "reloads"):
            case(lua54, player.host().decode(), engine, 10, mode, read("lifetime"), BOOT)
        print("PASS packaged engine switch and start shutdown, foreign cache and 100 reloads")
        return manifest


def invalid_inputs():
    with tempfile.TemporaryDirectory() as tmp:
        file = Path(tmp)/"bad"
        for fn, size in ((player.inputs, 7), (player.inputs, 60568158), (player.inputs, 40141587),
                         (player.original_files, 43403111), (player.catalog, 6208)):
            with file.open("wb") as stream:
                stream.truncate(size)
            try:
                fn(file)
            except ValueError:
                continue
            raise AssertionError(f"{fn.__name__} accepted unverified {size}-byte input")
    print("PASS donor, original and template mismatch rejection")


def mismatched_engines(lib):
    for owner in ("missing", "stale", "foreign", "incomplete", "before_handoff", "before_receipts",
                  "before_input", "before_effects", "before_hotfix"):
        injected = """
            local ownedEngine={cfg={},boost={},alive=true,shutdown=function()shutdowns=shutdowns+1 end}
            shutdowns=0
            if player_case=="foreign" then ownedEngine.wb14={} end
            package.preload['wb14.wp09_engine']=function()
                if player_case=="missing" then error("missing sidecar") end
                ownedEngine.wb14=ownedEngine.wb14 or _G.WB14_HOST
                if player_case~="before_effects" then ownedEngine.wb14_effect_bridge=ownedEngine.wb14.arm_events end
                if player_case~="before_hotfix" then ownedEngine.player_build=ownedEngine.wb14.PLAYER_BUILD end
                if player_case=="incomplete" then
                    ownedEngine.player_version=ownedEngine.wb14.VERSION
                    ownedEngine.driver115={key_confirm=function()return true end}
                elseif player_case:find("^before_") then
                    ownedEngine.player_version=ownedEngine.wb14.VERSION
                    local function no() return false end
                    ownedEngine.driver115={key_confirm=no,begin_draw=no,step_draw=no,cancel_draw=no,can_settle=no}
                    if player_case~="before_handoff" then ownedEngine.driver115.controller_changed=no end
                    if player_case=="before_input" or player_case=="before_effects" or player_case=="before_hotfix" then
                        local d=ownedEngine.driver115
                        d.offer=no;d.cancel_receipt=no;d.owns_receipt=no
                        if player_case~="before_input" then d.can_queue=no;d.blocks_fallback=no end
                    end
                end
                return ownedEngine
            end
        """
        case(lib, player.host().decode(), None, 9, owner, """
            tick(20,.1)
            assert(mod.alive and not mod.active_plugin and not mod.boost.current())
            assert(mod.weapon_host.stats.load_errors==1 and not mod.weapons[9].engine)
            local discarded=player_case=="stale" or player_case=="incomplete" or player_case=="before_handoff"
                or player_case=="before_receipts" or player_case=="before_input" or player_case=="before_effects"
                or player_case=="before_hotfix"
            assert(shutdowns==(discarded and 1 or 0))
            assert(ownedEngine.alive==not discarded and _G.WB14_HOST==nil)
            wpType=3;tick(3,.016)
            assert(mod.active_plugin.id=="wp03" and mod.active_plugin.external_hud)
            wpType=10;tick(3,.016);assert(mod.active_plugin.id=="wp10")
        """, "", injected)
    print("PASS", runtime(lib).lua_implementation, "missing, stale, foreign, incomplete and incompatible sidecars")


def release_check(path, manifest, template):
    from bench.existing import BASELINE
    assert player.PUBLIC == BASELINE
    files, scripts, expected = player.inputs(path)
    assert expected == BASELINE and len(files)==242 and set(scripts)=={cb.MAIN, cb.CB}
    assert not any("wp03" in n or "ls_boost" in n or "/ls_" in n for n in files)
    if manifest:
        assert cb.hashes(scripts) == {n: manifest["after"][n] for n in scripts}
        files[player_font.FONT] = player_font.build(files[player_font.FONT], scripts)
        assert all(cb.sha(data)==manifest["files"][name] for name,data in files.items())
    else:
        engine = scripts[cb.CB].decode()
        loader_cases(lua54, scripts[cb.MAIN].decode(), engine)
        replay(lua54, scripts[cb.MAIN].decode(), engine)
        player_cases(lua54, scripts[cb.MAIN].decode(), engine)
        cue_cases(lua54, scripts[cb.MAIN].decode(), engine)
        driver_cases(lua54, scripts[cb.MAIN].decode(), engine)
        handoff_cases(lua54, scripts[cb.MAIN].decode(), engine)
    if template:
        with tempfile.TemporaryDirectory() as tmp:
            output = player.make(path, out=Path(tmp), template=template)
            result = json.loads((output/player.MANIFEST).read_bytes())
            assert not manifest or result == manifest
            print("PASS public build", result["packages"])
    else:
        print("PASS public scripts and 242 WB14 resources. No retail HUD template in this check.")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--hud02", type=Path)
    ap.add_argument("--ascendance", type=Path)
    ap.add_argument("--release", type=Path, help="Run the real CB engine from the verified public donor")
    ap.add_argument("--hud-template", type=Path)
    args = ap.parse_args()
    if args.ascendance and not args.hud02:
        ap.error("--ascendance requires --hud02 in this comparison")
    if args.hud_template and not args.release:
        ap.error("--hud-template requires --release")
    invalid_inputs()
    for lib in (lua51, lua54):
        loader_cases(lib, player.host().decode())
        mismatched_engines(lib)
        replay(lib, player.host().decode(), None)
        player_cases(lib, player.host().decode(), None)
        cue_cases(lib, player.host().decode(), None)
        driver_cases(lib, player.host().decode(), None)
        handoff_cases(lib, player.host().decode(), None)
    verified = integration(args.hud02, args.ascendance) if args.hud02 else None
    if args.release:
        release_check(args.release, verified, args.hud_template)
