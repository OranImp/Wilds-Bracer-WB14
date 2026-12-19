"""Build WB14 L0 player from tracked source and a verified local resource donor.

Nothing is downloaded, executed from the donor or written to a game directory.
The observer and historical 1.x builders are not involved in this target.
"""
import io
import json
from pathlib import Path
import re
import zipfile

if not __debug__:
    raise RuntimeError("WB14 player checks require Python without -O or PYTHONOPTIMIZE")

from build import L0_VERSION as VERSION
from tools import build_cb07 as cb
from tools import player_font, player_registry, player_shared, player_arm, player_media

# The public ZIP and the SDK share the release version. Keep the provider-only
# pair distinct so mixed engines fail closed even when the SDK matches.
PLAYER_BUILD = VERSION + "+companion"
STANDALONE_BUILD = VERSION
MANIFEST = "manifest.json"

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist" / "l0-player"
MAIN, ENGINE = cb.MAIN, cb.CB
ORIGINAL = player_arm.ORIGINAL
PUBLIC = "39ae5c6499bdfbb690587a033cc3b86633c7cd614bf1b28e94a6c77e873ee806"
TEMPLATE = "44022e1a0596ecafa4c260e2d2d70cf729f92c7a97fb47d3f66733cf80f594a9"
CATALOG = "d32c4c19e8fa09136019ea7a59bf7bfff1ccf28bc0cb50e92fed791c831391f3"
NATIVE = "tools/wp03_ascendance_120.lua"
NATIVE_SHA = "339fd5f7a07595b6b31ebebb03e064f866ca24a2673048eead4bf6fcf69e3a6b"
MODULES = (
    "core/native", "core/d2d_guard", "core/hotkey", "core/config",
    "player/profiles", "player/session", "core/motion_banks", "core/vfx_sfx",
    "core/diagnostics", "core/combat_rules", "core/presentation", "core/weapon_host",
    "core/boost_audio", "core/command_result", "core/input", "core/dodge_delay", "player/driver_input",
    "core/motion_player", "boost/state", "combat/damage", "combat/offset",
    "ui/locales", "ui/catalog115", "player/surface", "player/hud", "ui/menu",
    "native2/gauntlet_animation", "native2/bracer_model", "player/animation",
    "boost/wp09_fx115", "player/hunter_effect", "player/bracer_cues",
    "player/weapon_sdk", NATIVE,
)
# Preserve the exact HUD02 catalog and prefab in both builds. Only the
# independent build adds a second, private catalog for a missing provider.
RESOURCES = (
    "natives/stm/l0_bracer115/wb_boost/hud/wb14_hud_gui025000.pfb.18",
    "natives/stm/wb_boost/catalog/hud.user.3",
    "natives/stm/wb_boost/wp10/wb10_ex.motbank.4",
    "natives/stm/wb_boost/wp10/wb10_ex.motlist.992",
)
FOLDERS = (
    "natives/stm/cb_boost/", "natives/stm/sound/wwise/cb_", "natives/stm/sound/wwise/wb14_",
    "natives/stm/wb_boost/sound/", "reframework/fonts/ChargeBladeUI-",
    "reframework/fonts/WB14UI-", "reframework/images/WB14_HUD_CB/",
)


def source(name):
    file = ROOT / NATIVE if name == NATIVE else ROOT / "src" / (name + ".lua")
    return file.read_text("utf8")


def guarded_lookup(body, fn, following, guard, expected):
    """Guard every managed receiver in the two fixed CB07 attachment walks.

    One getter can retire its own receiver before the next getter. Restrict
    rewriting to the audited functions. A new access requires another review.
    """
    start = body.index("    local function " + fn + "(")
    raw = body[start:body.index("    local function " + following + "(", start)]
    guarded, count = re.subn(r"(?<![.\w])(\w+)(?=:(?:get_field|call)\()", r"checked_object(\1)", raw)
    assert count == expected and guarded.count("checked_object(") == raw.count(":call(") + raw.count(":get_field(")
    helper = ("    local function checked_object(obj)\n"
              f'        if not {guard}(obj) then error("expired bracer reference") end\n'
              "        return obj\n    end\n")
    return raw, helper + guarded


def player_model(body):
    """Reuse the verified CB07 resolver. Keep the legacy build byte-identical."""
    def section(start, end):
        pos = body.index(start)
        return body[pos:body.index(end, pos)]

    sync = "    function api.sync(now,s)"
    return cb.edit(body, [
        (section("    function api.claim(", "    local function owner("), source("player/claims")),
        ("local function owner(p)", "local function owner(p,releasing,audio)"),
        ('if p.id=="wp03" then return "weapon" end',
         'if p.id=="wp03" then return "weapon" end\n'
         '        if not releasing and not audio and api.yielded(p.id) then return "manual" end'),
        (section("        -- HUD02 marks wp10", "    local function live("),
         source("player/mount_owner")),
        ("or (claims[p.id] and next(claims[p.id]))", "or claimed(p.id,releasing)"),
        ("        local ok,v=pcall(o.call,o,k)",
         "        if not live(o) then return end\n        local ok,v=pcall(o.call,o,k)"),
        ('if typ then return o:call("getComponent(System.Type)",typ) end',
         'if typ and live(o) then return o:call("getComponent(System.Type)",typ) end'),
        guarded_lookup(body, "resolve", "change", "live", 25),
        ('if wp~=9 and wp~=10 then return nil,"unregistered" end',
         'local p=mod.weapons[wp]\n'
         '        if not p or p~=mod.active_plugin or not p.bracer or p.bracer.external\n'
         '            or p.bracer~=mod.bracer_profiles[p.id] then return nil,"unregistered" end'),
        (section("    local function change(", "    local function stop(reason)"), source("player/mount_write")),
        ("if lease and lease.key~=b.key then", "if lease and (lease.revoked or lease.key~=b.key) then"),
        ('                    stop("write_rejected");blocked=true;return',
         '                    if pending.revoked or owner(p) then stop("external");return end\n'
         '                    stop("write_rejected");blocked=true;return'),
        (sync, source("player/mount") + sync),
    ])


def player_effects(body):
    """Validate at the final slot/container access, after intervening getters."""
    body = cb.edit(body, [
        guarded_lookup(body, "source", "vector", "valid", 22),
        ('if not valid(list) or list:call("get_Count")~=1 then',
         'if not valid(list) or list:call("get_Count")~=1 or not valid(list) then'),
        ('if owned(unit) then return unit.container:call("killAll()")',
         'if owned(unit) and valid(unit.container,containerType) and id(unit.container)==unit.id '
         'then return unit.container:call("killAll()")'),
        ('assert(el:call("getResourcesCount")==1,"missing resource slot")',
         'assert(el:call("getResourcesCount")==1 and valid(el,elementType) '
         'and valid(res.holder,holderType),"missing resource slot")'),
        ('assert(el:call("getResourcesCount")==1,"invalid resource count")',
         'assert(valid(el,elementType) and el:call("getResourcesCount")==1 and valid(el,elementType),"invalid resource count")'),
        ('assert(el:call("getResourcesCount")==1,"resource slot changed")',
         'assert(valid(el,elementType) and el:call("getResourcesCount")==1 and valid(el,elementType),"resource slot changed")'),
        ('            st.requests=st.requests+1',
         '            local fresh=source(cb,s)\n'
         '            assert(fresh and fresh.key==s.key and session==s and valid(unit.list)\n'
         '                and valid(unit.element,elementType) and valid(fresh.body,"via.GameObject")\n'
         '                and valid(fresh.provider,"via.effect.script.EPVStandard"),"lost effect owner")\n'
         '            live=fresh\n            st.requests=st.requests+1'),
        ('        local count=c:call("getEffectNum")',
         '        assert(valid(c,containerType) and id(c)==s.loop.id,"lost loop")\n'
         '        local count=c:call("getEffectNum")\n'
         '        assert(valid(c,containerType) and id(c)==s.loop.id,"lost loop after count")'),
    ])
    # Share the audited resource and joint checks, never the live session,
    # owner token, private container, or fault latch. Keep CB07 byte-identical.
    allowed = "    local function allowed(cb)\n"
    mount = body[body.index("        -- Existing or ambiguous model"):body.index("        local tr=checked_object(body)")]
    body = cb.edit(body, [
        ("    mod.bracer_fx=fx\n", "    -- Local session, registered by the L0 channel owner.\n"),
        ("    mod.stats.bracer_fx=st\n", "    st.weapon=weapon\n"),
        ("    function fx.stop()", "    function fx.release()\n"
         "        fx.stop();resources={};last=nil\n    end\n    function fx.stop()"),
        (allowed, allowed + "        if shared then return cb==mod and mod.bracer_cues.allowed(weapon) end\n"),
        ('        local key=table.concat({h,body,hand,r.serial},"/")',
         '        local key=table.concat({h,body,hand,r.serial},"/")\n'
         '        if shared then key=key.."/"..mod.stats.player.generation end'),
        ("and not cb.flame.disabled", "and (shared or not cb.flame.disabled)"),
        ('call("get_WeaponType")~=9', 'call("get_WeaponType")~=weapon'),
        (mount, '''        local attachment="forearm"
        local model=checked_object(a):get_field("_GauntletObject")
        if model then
            if not shared then st.mount="model";return nil,"existing_model" end
            -- Only the model adapter can authenticate an existing mount.
            attachment=mod.bracer_model.forearm_key(model,weapon)
            if not attachment then return nil,"model_pending" end
        elseif checked_object(a):get_field("_GauntletSlinger") then
            st.mount="slinger";return nil,"existing_mount"
        end
        st.mount="forearm"
'''),
        ("{id(a),id(tr),id(provider)}", "{id(a),id(tr),id(provider),attachment}"),
        ('        if not live then stop(reason);return end',
         '        if reason=="model_pending" and not s.key and now-s.start<.5 then report(reason);return end\n'
         '        if not live then stop(reason);return end'),
    ])
    assert body.startswith("-- Shield-only") and body.rstrip().endswith("\nend")
    inner = body[body.index("\ndo\n")+4:].rstrip()[:-4]
    return cb.edit(source("player/arm_effects"), [("        -- CHECKED_EFFECT", inner)])


def player_audio(body):
    # The player dispatches from paid entries. Clip changes may include a
    # rejected first pose, a preview or an ordinary unpaid follow-up.
    start = body.index("        pursuit={user=")
    body = body[:start] + body[body.index("        gauntlet={", start):]
    start = body.index("            -- Dispatch on the main update,")
    end = body.index("            -- Track active playing status", start)
    body = body[:start] + body[end:]
    start = body.index("        local okC,info=pcall(")
    end = body.index('        if type(id)~="number"', start)
    body = body[:start] + source("player/audio_dispatch") + "\n" + body[end:]
    return cb.edit(body, [
        ("and mod.active_plugin.external_gauntlet~=true",
         "and (mod.active_plugin.external_gauntlet~=true or mod.bracer_cues.audio_owner())"),
        ('return info:call("MemberwiseClone()"):add_ref() end',
         'if not live(info) then return end\n'
         '                                local copy=info:call("MemberwiseClone()")\n'
         '                                if live(copy) and copy~=info then return copy:add_ref() end\n'
         '                            end'),
        ('                                cloned:set_field("_OffsetGameObj","")',
         '                                if not live(cloned) then return end\n'
         '                                cloned:set_field("_OffsetGameObj","")\n'
         '                                if not live(cloned) then return end'),
        ('dispatch_cue(cueKey,cue,now)', 'dispatch_cue(cueKey,cue,now,current)'),
        ('local ok,res=pcall(dispatch_cue,(opts and opts.channel) or cueName,cue,os.clock())',
         'local ok,res,retired=pcall(dispatch_cue,(opts and opts.channel) or cueName,cue,os.clock(),opts and opts.current)\n'
         '        if ok and retired then return false end'),
    ])


def player_input(body):
    """Limit Z filtering to this player. Keep the observer and 1.x samplers unchanged."""
    clear = "    function inp.clear()\n"
    frame = "    function inp.update()\n"
    ui = "        if not mod.cfg.enabled or isRefMenu or isStandalone or (mod.hotkey and mod.hotkey.capture) then\n"
    buffered = "        local ct=inp.cmd_types and inp.cmd_types[kind]\n"
    buttons = "        local pad_l3=vkey_on(pad,idx.l3)\n"
    return cb.edit(body, [
        (clear, clear + "        mod.driver_input.clear()\n"),
        (frame, frame + "        mod.driver_input.begin_frame()\n"),
        ('            inp.queue("driver")', "            mod.driver_input.queue()"),
        (ui, ui + "            mod.driver_input.clear()\n"),
        (buffered, '        if (kind=="primary" or kind=="secondary") and mod.driver_input.matches() then return false end\n'
         + buffered),
        (buttons, "        primary_down,secondary_down=mod.driver_input.sample(primary_down,secondary_down,merged,pad)\n"
         + buttons),
    ])


def standalone_audio(body):
    route = source("player/standalone_audio")
    # Check Lua against exactly the stems and pinned trigger pairs in the
    # media builder. An old list or mixed event pair is not usable.
    for key, stem in player_shared.BANKS.items():
        user = player_shared.BANK_LISTS[key].removeprefix(player_shared.STM).removesuffix(".3")
        bank = player_shared.BANK_FILES[key].removeprefix(player_shared.STM).removesuffix(".1.x64")
        assert f'BANKS.{key}={{user="{user}",bank="{bank}",id=0x{player_media.bank_id(stem):08x}}}' in route
        for name, (trigger, event) in player_media.CUES[key].items():
            if key == "hud":
                assert f'CUES.{name}.trigger,CUES.{name}.event=0x{trigger:08x},0x{event:08x}' in route
            else:
                assert f'{name}={{bank="gauntlet",trigger=0x{trigger:08x},event=0x{event:08x},' in body
    return cb.edit(body, [
        ('    local ba={', route + '\n    local ba={'),
        ('    mod.boost_audio=ba', '''    ba.stats.source=audio_source
    ba.stats.arm_bank=BANKS.gauntlet.id
    ba.stats.hud_bank=BANKS.hud.id
    ba.stats.requests={gauntlet=0,hud=0}
    ba.stats.playing_ids={gauntlet=0,hud=0}
    ba.stats.closed_without_id={gauntlet=0,hud=0}
    mod.boost_audio=ba'''),
        ('and (ba.request.gauntlet or ba.request.hud)', 'and (ba.request.gauntlet or ba.request.hud) and audio_current()'),
        ('        if is_bank_registered(container,spec.bank) then',
         '        if not audio_current() then return false end\n        if is_bank_registered(container,spec.bank) then'),
        ('        if not entry.requested then', '        if not entry.requested and audio_current() then'),
        ('            if s.paused then', '''            -- Muting one channel must take effect even during the post-pause
            -- stabilization window. New loads still wait for a stable owner.
            if audio_source=="standalone" and ba.container then
                if not ba.request.gauntlet then drop_bank("gauntlet") end
                if not ba.request.hud then drop_bank("hud") end
                ba.stats.banks=(ba.stats.gauntlet and 1 or 0)+(ba.stats.hud and 1 or 0)
                ba.ready=ba.stats.banks>0;ba.stats.ready=ba.ready
            end
            if s.paused then'''),
        ('        e.stopped=true', '        e.stopped=true\n        if not e.playing then count(ba.stats.closed_without_id,e.bank) end'),
        ('        ba.stats.plays=ba.stats.plays+1',
         '        count(ba.stats.requests,cue.bank)\n        ba.stats.plays=ba.stats.plays+1'),
        ('                            e.playing=pid',
         '                            e.playing=pid\n                            count(ba.stats.playing_ids,e.bank)'),
    ])


def standalone_module(name, body):
    """Keep the companion, CB07 and the pinned read-only adapter unchanged."""
    if name == "core/config":
        return source("player/standalone_json") + "\n" + cb.edit(body, [
            ("pcall(json.load_file,mod.CONFIG_FILE)", "pcall(mod.read_optional_json,mod.CONFIG_FILE)"),
        ])
    if name == "native2/gauntlet_animation":
        return cb.edit(body, [
            ("pcall(json and json.load_file,file)", "pcall(mod.read_optional_json,file)"),
        ])
    if name == "player/profiles":
        return body + "\n" + source("player/standalone") + "\n" + source("player/standalone_draw")
    if name == "core/boost_audio":
        return standalone_audio(body)
    if name == "ui/catalog115":
        return cb.edit(body, [
            ('        if not (p and p.bracer and p.bracer.hud=="catalog" and nh and nh.drawing\n'
             '            and nh.parameters and nh.parameters.weapon==p.id and mod.cfg.boost_hud and mod.cfg.native_hud',
             '''        local backup=nh and not nh.drawing and nh.number_fallback
        local native=nh and nh.drawing and nh.parameters and p and nh.parameters.weapon==p.id
        if nh then nh.stats.number_fallback=nil end
        if not (p and p.bracer and p.bracer.hud=="catalog" and nh and (native or
                (backup and backup.weapon==p.id and backup.generation==mod.stats.player.generation
                and mod.stats.l0.mode=="standalone" and not mod.boost.paused and not p.external_hud))
            and mod.cfg.boost_hud and mod.cfg.native_hud'''),
            ('        local a=nh.stats.parameters\n        if not a or not a.mode then return end',
             '        local a=backup or nh.stats.parameters\n        if not a or (not backup and not a.mode) then return end'),
            ('        nh.stats.numbers=value', '        nh.stats.numbers=value\n        if backup then nh.stats.number_fallback=true end'),
        ])
    if name == "player/driver_input":
        return cb.edit(body, [
            ("local function independent()", "local function independent(sprinting)"),
            ("or key.down(0x10) or", "or (not sprinting and key.down(0x10)) or"),
            ('if vk~=z and command:match("^ATTACK_") and key.down(vk) then return true end',
             'if vk~=z and command:match("^ATTACK_") and key.down(vk)\n'
             '                and not (sprinting and vk==0x10 and command=="ATTACK_SP_B") then return true end'),
            ('        if independent() then return false,"manual" end',
             '        -- Identify held sprint only after validating both input streams.'),
            ('        for _,i in ipairs(attack) do',
             '        local sprinting=mod.driver_dash(merged,pad,button)\n'
             '        if independent(sprinting) then return false,"manual" end\n'
             '        for _,i in ipairs(attack) do'),
            ('or independent() then return false,"changed"', 'or independent(sprinting) then return false,"changed"'),
        ])
    if name == "weapons/wp10_insect_glaive":
        pose = "mod.glaive_driver_pose(cat,idx,short)"
        return cb.edit(body, [
            ("p.step_draw(now,short)", f"p.step_draw(now,{pose})"),
            ("p.handle_driver(now,short)", f"p.handle_driver(now,{pose},short)"),
        ])
    if name == "player/wp10_draw":
        return cb.edit(body, [
            ("function p.handle_driver(now,short)", "function p.handle_driver(now,short,origin)"),
            ("st.from=short", "st.from=origin or short"),
        ])
    if name == "player/hud":
        # Preserve the companion build, its tests and the single HUD owner.
        route = source("player/standalone_hud")
        for path in (player_shared.PROVIDER_URI, player_shared.PRIVATE_URI, player_shared.PRIVATE_CATALOG):
            assert route.count('"' + path + '"') == 1
        return cb.edit(body, [
            ('    local uri="' + player_shared.PROVIDER_URI + '"', '    local uri'),
            ('"wb_boost/catalog/hud.user"', 'catalog_path'),
            ('    local function prepare(now)', route + '\n    local function prepare(now)'),
            ('        if not v then st.numbers=nil end',
             '        if not v then st.numbers=nil;st.number_fallback=nil;nh.number_fallback=nil;nh.last_hud=nil;nh.ready_since=nil end'),
            ('            if obj:call("get_Ready")~=true then st.state="waiting_resource";return false end',
             '            if not prefab_ready(obj,now) then return false end'),
            ('    local function update(now,s)', source("player/standalone_feedback") + '\n    local function update(now,s)'),
            ('        local ok,err=pcall(update,now,s or mod.presentation.active_state())',
             '        s=s or mod.presentation.active_state()\n        local ok,err=pcall(update,now,s)'),
            ('            mod.fail("native_hud",err)\n        end',
             '''            mod.fail("native_hud",err)
        end
        local feedback_ok,why=pcall(feedback,s)
        if not feedback_ok then
            nh.last_hud=nil;nh.number_fallback=nil
            st.feedback_error=tostring(why)
        end'''),
            ('        if not prepare(now) then',
             '        if not select_catalog() then return end\n        if not prepare(now) then'),
            ('local inst=obj:call("instantiate(via.vec3)",pos)', 'local inst=instantiate_hud(obj,pos)'),
        ])
    if name == "boost/state":
        start = body.index("    function b.record_wound_break()")
        old_wound = body[start:body.index("    function b.grant_counter(", start)]
        body = cb.edit(body, [
            (old_wound, '    function b.record_wound_break() return mod.recovery.wound(b) end\n\n'),
            ('s.serial=(s.serial or 0)+1;s.reason=reason',
             's.serial=(s.serial or 0)+1;s.reason=reason\n        mod.recovery.reset(s)'),
            ('s.reserve=s.reserve+n', 's.reserve=s.reserve+n\n        s.last_credit_rate=rate or 1'),
            ('local rate=mod.bracer_rate and units(s)==native and mod.bracer_rate() or mod.DEV.boost_natural_per_second or 1\n'
             '            owner.add(rate*dt,"natural")', 'mod.recovery.passive(owner,dt)'),
            ('function b.record_hit(actionObj)', 'function b.record_hit(actionObj,hit)'),
            ('            b.state.action_hits=b.state.action_hits+1\n'
             '            mod.rules.reward(b.add_reserve,mod.DEV.boost_hit_points or 1)',
             '            if hit then\n'
             '                if not mod.recovery.hit(b,mod.cache.hunter,hit,mod.DEV.boost_hit_points or 1) then return end\n'
             '            else mod.rules.reward(b.add_reserve,mod.DEV.boost_hit_points or 1) end\n'
             '            b.state.action_hits=b.state.action_hits+1'),
        ])
        return body + "\n" + cb.edit(source("player/recovery"), [("    -- ENEMY_CATEGORY", source("player/enemy_category"))])
    if name == "combat/damage":
        return cb.edit(body, [
            ('                if not (current(h) and live(hit)) then return end\n                local plugin=mod.active_plugin',
             '                local plugin=mod.active_plugin\n'
             '                if not plugin or plugin.hosted or plugin.bracer.external or not live(hit)\n'
             '                    or not mod.input_weapon_is_current(h) or mod.boost.paused or mod.boost.in_tent then return end'),
            ('                if not current(h) then return end\n                d.hits=d.hits+1',
             '                if not mod.input_weapon_is_current(h) then return end\n                d.hits=d.hits+1'),
            ('mod.boost.record_hit(act)', 'mod.boost.record_hit(act,hit)'),
        ])
    if name == "ui/menu":
        anchor = "            if mod.bracer_profiles then mod.diag.draw_controls() end"
        current = "        local external=p and p.external_hud"
        label = '(t.gauntlet_model_opt or "Physical Gauntlet Model")'
        return cb.edit(body, [
            (anchor, anchor + '\n            mod.recovery.draw(cfg.language=="zh")'),
            (current, current + '\n        if ui.tab~=4 and mod.arm_notice then mod.arm_notice(p) end'),
            (label, '(cfg.language=="zh" and "护腕模型与特效总开关" or "Enable bracer models and effects globally")'),
        ])
    if name == "lifecycle":
        return cb.edit(body, [('        and run("boost",mod.boost.install)',
                               '        and run("boost",mod.boost.install)\n'
                               '        and run("recovery",mod.recovery.install)')])
    if name == NATIVE:
        return 'if mod.stats.l0.adapter then\n' + body + '\nend'
    if name == "player/animation":
        menu = body[body.index('    function mod.player_menu(p)'):body.rindex('\nend')]
        return cb.edit(body, [
            (menu, source("player/arm_menu").rstrip()),
        ])
    if name == "native2/bracer_model":
        anchor = "    local function resolve(releasing,wp)\n"
        start = body.index('        local a=live(status) and checked_object(status):get_field("_AscendanceBoostAbility")')
        end = body.index('        if not go(mount) then return nil,"no_slinger" end', start)
        arm = source("player/arm120")
        assert arm.count('"' + player_arm.URI + '"') == 1
        assert arm.count('"' + player_shared.ARM_CATALOG_FILE.removeprefix(player_shared.STM).removesuffix(".3") + '"') == 1
        return cb.edit(body, [
            (anchor, arm + anchor),
            (body[start:end], """        local a,mount,arm,reason=ownership(status)
        if not a then return nil,reason end
        local idle=not releasing and mount and arm and idle_pair(h,body,a,mount,arm)
        if not releasing and (not mount and not arm or idle) then
            mount,arm,reason=private_pair(h,body,a,wp,idle)
            if not mount then return nil,reason end
        elseif private or loading then
            return nil,"native_handoff"
        end
"""),
            ("        local old=lease\n        lease=nil", """        local old=lease
        lease=nil
        if private or loading then
            drop_private()
            return
        end"""),
            ("            stop(reason);nextSample=now+.25;return", """            if reason=="arm_pending" then report(reason);nextSample=now+.025;return end
            if private and reason~="native_handoff" and reason~="mount_changed" then failed=true end
            stop(reason);nextSample=now+.25;return"""),
            ("        if not (auth.Enabled or", "        if not (private or auth.Enabled or"),
            ("    function api.motion_target(id,switched)",
             cb.edit(source("player/arm_joints"), [('PRIVATE_ARM_BANK', json.dumps(player_arm.private(player_arm.BANK).lower()))]) +
             "    function api.motion_target(id,switched)"),
        ])
    if name == "boost/wp09_fx115":
        cleanup = body[body.index("    local function sole("):body.index("    local function stop(reason)")]
        start = body.index('        local a=valid(status) and checked_object(status):get_field("_AscendanceBoostAbility")')
        native = body[start:body.index('        st.mount="forearm"', start)]
        checks = cb.edit(native.replace('        local attachment="forearm"\n', ''), [
            ("""            if not shared then st.mount="model";return nil,"existing_model" end
            -- Only the model adapter can authenticate an existing mount.
            attachment=mod.bracer_model.forearm_key(model,weapon)""",
             """            local api=mod.bracer_model
            attachment=api.idle_key and api.idle_key(weapon,a,checked_object(a):get_field("_GauntletSlinger"),model)
            if not attachment and shared then attachment=api.forearm_key(model,weapon) end
            if not attachment then st.mount="model" end"""),
        ])
        checks = "\n".join("    " + line for line in checks.splitlines())
        selection = cb.edit(source("player/standalone_forearm"), [('            -- NATIVE_OWNER_CHECKS', checks)])
        tint = ("        -- The two color defaults in the original EFX match the authored EPV.\n"
                "        -- Do not tint the whole container or edit a shared element.")
        return cb.edit(body, [(native, selection),
                              (cleanup, source("player/spark_cleanup")),
                              ("        st.serial=r.serial;st.gesture=",
                               "        st.cleanup_flash=nil;st.cleanup_loop=nil\n        st.serial=r.serial;st.gesture="),
                              (tint, source("player/forearm_blue").rstrip()),
                              ('{id(a),id(tr),id(provider),attachment}', '{owner,id(tr),id(provider),attachment}'),
                              (player_shared.FX, player_shared.SPARK_URI),
                              ('        local tr=checked_object(body):call("get_Transform")',
                               source("player/spark_source") + '        local tr=checked_object(body):call("get_Transform")'),
                              ('return {provider=provider,body=body,key=',
                               'return {provider=provider,body=target,joint=joint,key='),
                              ('assert(asset=="001" or asset=="020")',
                               'assert(asset=="000" or asset=="001" or asset=="020")'),
                              ('unit.element:set_field("JointName",arm)', 'unit.element:set_field("JointName",live.joint)'),
                              ('rotation,live.body,arm,nil)', 'rotation,live.body,live.joint,nil)'),
                              ('s.loop=prepare(cb,"001")',
                               'local loop=s.arm_mode=="gauntlet" and "000" or "001"\n            s.loop=prepare(cb,loop)'),
                              ('st.loop_asset="001"', 'st.loop_asset=loop'),
                              ('then report("playing")','then st.visibility="unverified";report("playing")')])
    return body


def host(standalone=False):
    adapters = player_registry.load(VERSION,ROOT)
    if cb.sha(source(NATIVE).encode("utf8")) != NATIVE_SHA:
        raise ValueError("The read-only Ascendance 1.20 adapter has changed")
    chunks = ["local PLAYER_VERSION=" + json.dumps(VERSION),
              "local PLAYER_BUILD=" + json.dumps(STANDALONE_BUILD if standalone else PLAYER_BUILD), source("player/header"),
              source("player/engine_loader"),
              "local function initialize_runtime()"]
    weapons = player_registry.validate_bindings(adapters, ROOT)
    for name in (*MODULES, *weapons, "lifecycle"):
        body = source(name)
        if name == "player/profiles":
            body = cb.edit(body, [("        -- PLAYER_PROFILES", player_registry.lua_profiles(adapters))])
        if name == "core/input":
            body = player_input(body)
        if name == "core/command_result":
            # Retain the cold path for the default 1.20 profile. Any future
            # third handler automatically falls back to the generic router.
            body = cb.edit(body, [
                ('#cr.handlers==1 and cr.handlers[1].label=="dodge_delay"',
                 '#cr.handlers==2 and cr.handlers[1].label=="driver_input"\n'
                 '                    and cr.handlers[2].label=="dodge_delay" and not mod.driver_input.interested(cmd)'),
            ])
        if name == "core/weapon_host":
            body = cb.edit(body, [
                ('pcall(require,p.engine_module)', 'pcall(load_player_engine,p.engine_module)'),
                ('d.version or "?"', 'd.version or "-"'),
            ])
            receipt = 'type(e.driver115.owns_receipt)~="function"'
            body = cb.edit(body, [(receipt, receipt + '\n                    or e.wb14_effect_bridge~=mod.arm_events'
                                  '\n                    or e.player_build~=mod.PLAYER_BUILD'
                                  '\n                    or type(e.driver115.can_queue)~="function"'
                                  ' or type(e.driver115.blocks_fallback)~="function"')])
        if name == "ui/menu":
            assert body.count("tostring(mod.VERSION)") == 3
            body = body.replace("tostring(mod.VERSION)", "tostring(mod.PLAYER_BUILD)")
        if name == "player/weapon_sdk":
            body = cb.edit(body, [("-- PLAYER_ROUTE_TABLE", player_registry.lua_routes(adapters))])
        if name == "core/config":
            # Register before the first load. A legacy schema migration can
            # immediately persist defaults, before any input module runs.
            prefs = "".join("yield_"+key+"=false," for key in sorted(adapters))
            body = cb.edit(body, [("        dodge_delay_scope=1,",
                                  "        dodge_delay_scope=1,player_dodge_scope=3,"+prefs)])
        if name == "native2/bracer_model":
            body = player_model(body)
        if name == "native2/gauntlet_animation":
            anchor = "    function api.select(id)"
            body = cb.edit(body, [(anchor, source("player/rebind") + anchor)])
        if name == "boost/wp09_fx115":
            body = player_effects(body)
        if name == "core/boost_audio":
            body = player_audio(body)
        if name == "ui/locales":
            body = cb.edit(body, [
                ("Use Native GUI025000 Boost HUD (Auto-Fallback)", "Show GUI025000 Boost HUD"),
                ("启用原生 GUI025000 增幅 HUD（失败自动回退）", "显示 GUI025000 增幅 HUD"),
                ("Enable Test new audio (select banks below)", "Enable WB14 audio"),
                ("启用新音效测试（下方选择音库）", "启用 WB14 音效"),
                ("增幅开关: %s / 手柄 %s", "仅开启或重开增幅  %s / 手柄 %s"),
                ("增幅驱动技: %s / %s+攻击1+攻击2 / 手柄 %s", "增幅并出招  %s / %s+攻击1+攻击2 / 手柄 %s"),
                ("增幅发动动作单键", "增幅并出招的单键"),
                ("Boost: %s / Pad %s", "Start or restart Boost only  %s / Pad %s"),
                ("Driver: %s / %s+Attack1+Attack2 / Pad %s", "Boost and attack  %s / %s+Attack1+Attack2 / Pad %s"),
                ("Beta Space / Dodge Chord Delay", "Dodge delay"),
                ("Beta 空格延迟判定（防组合招按晚误翻滚）", "闪避延迟"),
            ])
        chunks.append(standalone_module(name, body) if standalone else body)
    chunks.extend(("end", source("core/bootstrap"), "initialize_bootstrap(mod,initialize_runtime)", "return mod", ""))
    text = "\n".join(chunks)
    # Scan the final host, including labels outside translation tables and
    # any optional adapters. The engine registers before the first menu draw.
    ascii_range = "        for cp=0x20,0x7E do cps[cp]=true end\n"
    load = "        local ok,f=pcall(imgui.load_font,ui.font_name,24,ranges)"
    text = cb.edit(text, [
        (ascii_range, ascii_range
         + f'        collect_utf8_codepoints("{player_font.glyphs(text)}",cps)\n'
         + '        local cb=mod.weapons[9] and mod.weapons[9].engine\n'
         + '        if cb then collect_utf8_codepoints(cb.font_glyphs,cps) end\n'),
        (load, "        ui.font_ranges=ranges\n" + load),
    ])
    assert text.count(source(NATIVE)) == 1
    assert text.count('call("instantiate(via.vec3)"') == 1
    for forbidden in ("wp03_engine", "wp03_long_sword", "ls_boost/", "wb14_gauntlet.pfb", "WB14_HUD/",
                      'create_instance("via.Prefab")', "mod.arm115", "set_ParentJoint"):
        assert forbidden not in text, forbidden
    return text.encode("utf8")


def guard_collections(text):
    """Only positional reads in the pinned wp09 source. Dictionary keys are not slots."""
    for receivers, pattern, kind, expected in (
        ("values|lists|players|rows|list|providers|elements|external|ranges|data",
         r"""call\(["']get_Item["'],(\w+)\)""", "get_Count", 23),
        ("list|banks|offsets", r"get_element\((\w+)\)", "get_Length", 13),
        ("raw|keys|values", r"get_element\((\w+)\)", "get_size", 6),
    ):
        text, n = re.subn(r"\b(" + receivers + "):" + pattern,
                          r'mod.wb14.checked_item(\1,\2,"' + kind + '")', text)
        assert n == expected, (kind, n)
    assert ":get_element(" not in text
    remaining = re.findall(r"""(\w+):call\(["']get_Item["'],([^)]+)\)""", text)
    assert remaining == [("map", "10"), ("requests", "e.id"), ("requests", "e.id"), ("r", "a.id")]
    return text


def draw_driver(text):
    # Keep the upstream polling, keyboard conflicts, input buffers and
    # single ledger. Split Z from G only at the validated stowed edge.
    entry = "    function boost.inputs(input,sample_only)\n"
    claim = "        local key_down=modifier and not boost.key_down and not pad_conflict\n"
    blocked = '            or not mod.cache.hunter or not input or menu or input:get_field("_SealAll")==true then\n'
    pad = "        local pad=boost.controller_input()\n"
    extra = "        if owner.input_resync then\n"
    capture = "            mod.dismount_input.capture(boost.intent)\n            mod.axe_wound.capture(boost.intent)\n"
    defer = "            if boost.pad_chord.defer(category,index,method)then\n"
    dispatch = ("        if not eligible then return end\n"
                "        if boost.perform(b)then storage.cb_boost_request_result=true;return sdk.PreHookResult.SKIP_ORIGINAL end\n")
    edits = [
        (pad, pad + "        if light and heavy and mod.wb14.driver_input.shield(input,pad) then light=false;heavy=false end\n"),
        (extra, "        if mod.wb14.driver_input.shield(input) then return false end\n" + extra),
        (capture, "            if fresh_driver and not mod.driver115.can_queue(boost.intent.mode) then boost.intent=nil\n"
         "            else\n" + capture.replace("            mod.", "                mod.") + "            end\n"),
        # The existing legal cancel window and successful redirects have priority.
        # Filter only the voluntary fallthrough after a missing or rejected ticket.
        (defer, "            local stop=mod.driver115.blocks_fallback(category,index,storage)\n"
         "            if stop then return stop end\n" + defer),
        (dispatch, "        if eligible and boost.perform(b)then storage.cb_boost_request_result=true;return sdk.PreHookResult.SKIP_ORIGINAL end\n"
         "        return mod.driver115.blocks_fallback(category,index,storage)\n"),
        (entry, source("player/wp09_draw") + "\n" + entry + "        if mod.driver115.requesting then return end\n"),
        ("    function boost.request(args,storage,method)\n",
         "    function boost.request(args,storage,method)\n"
         "        if mod.driver115.requesting or not mod.driver115.bound() then return end\n"),
        (blocked, "            or not mod.driver115.bound()\n"
         + blocked + '            mod.driver115.cancel_draw("disabled")\n'),
        ("        local driver_edge=fresh_driver and not held and not boost.input_on(input,api.boost_dodge)",
         "        local driver_edge=fresh_driver and not mod.driver115.busy() and not held and not boost.input_on(input,api.boost_dodge)"),
        (claim, claim +
         "        if mod.driver115.drawing then\n"
         "            local conflict=modifier or held or neutral or pad_conflict or light or heavy or guard_key\n"
         "                or boost.input_on(input,api.boost_dodge)\n"
         "            mod.driver115.step_draw(h,w,s,now,sample_only,conflict)\n"
         "            boost.key_down=modifier;boost.held=held;boost.pad_neutral=neutral;boost.neutral_held=neutral\n"
         "            return\n"
         "        end\n"),
        ("            boost.begin_neutral(h,w,not pending.driver_stowed)",
         "            if pending.driver_stowed then\n"
         "                if not (modifier or light or heavy or guard_key or pad_conflict) then\n"
         "                    mod.driver115.begin_draw(h,w,s,now)\n"
         "                end\n"
         "            else boost.begin_neutral(h,w,true) end"),
        ("local i={driver_serial=b.driver_serial,chord=-b.serial,",
         "local i={driver_serial=b.driver_serial,driver_generation=b.driver_generation,chord=-b.serial,"),
        ("            ticket.driver_restart=true\n",
         "            ticket.driver_restart=true\n            ticket.driver_generation=input.driver_generation\n"),
        ("    function driver.tag(ticket,input)\n",
         "    function driver.tag(ticket,input)\n        ticket.wb14_generation=mod.wb14.stats.player.generation\n"),
        ("cancelling=cancelling,boost_serial=boost.state.serial,stowed=stowed,",
         "cancelling=cancelling,boost_serial=boost.state.serial,stowed=stowed,wb14_generation=mod.wb14.stats.player.generation,"),
        ("        if ticket.boost_paid then return true end\n",
         "        if ticket.boost_paid then return true end\n"
         "        if not mod.driver115.can_settle(ticket) then return false end\n"),
    ]
    for cond in ("mod.hotkey.release_required", "restricted", "boost.disarmed"):
        anchor = "        if " + cond + " then\n"
        edits.append((anchor, anchor + '            mod.driver115.cancel_draw("interrupted")\n'))
    return cb.edit(text, edits)


def receipt_driver(text):
    # Preserve the complete, pinned payment function. Only the three audited
    # entry sites may present a receipt. Normal follow-ups keep their policy.
    pay = "    function boost.pay(ticket,route)\n"
    restore = "    function boost.restore(saved,session,quest,legacy_started)\n"
    start = text.index(pay)
    original = text[start:text.index(restore, start)]
    wrapped = cb.edit(original, [
        (pay, "    local function charge_ticket(ticket,route,permit)\n"),
        ('"activation",manual)', '"activation",manual,permit)'),
    ])
    entry = "    function boost.inputs(input,sample_only)\n"
    neutral = "        boost.neutral=s\n"
    # Protect the actual gesture / stop request as a unit. Keep the original
    # code and its early returns, and do not swallow unrelated engine faults.
    end = text.index("    end\n    -- While the actual Guard request", text.index(neutral))
    submit = text[text.index(neutral):end]
    finished = "        local s=boost.neutral;boost.neutral=nil;boost.key_claim=nil\n"
    edits = [
        (original, wrapped + source("player/wp09_payment") + "\n"),
        (entry, source("player/wp09_receipts") + "\n" + entry),
        ("        if mod.driver115.requesting then return end\n",
         "        if mod.driver115.requesting then return end\n"
         "        if quick.pending or axe.pending then mod.driver115.check_entry(boost.current_state) end\n"),
        (submit, "        if keyboard then\n"
         "            s.wb14_neutral=true\n"
         '            if not mod.driver115.offer(s,"neutral") then return false end\n'
         "        end\n"
         "        local function submit_neutral()\n" + submit +
         "        end\n"
         "        if not keyboard then return submit_neutral() end\n"
         "        local ok,accepted=pcall(submit_neutral)\n"
         "        if ok then return accepted end\n"
         "        if mod.wb14.weapon_sdk.submit_failed(s.wb14_receipt) then return false end\n"
         "        error(accepted)\n"),
        (finished, finished + "        mod.driver115.cancel_receipt(s)\n"),
        ('boost.pay(s,"neutral")', 'boost.pay(s,"neutral",wb14_entry_proof)'),
    ]
    for flow, route in (("axe", "axe"), ("quick", "sword")):
        anchor = f"        mod.driver115.tag(p,i)\n        {flow}.pending=p"
        error = f"        if not ok then {flow}.pending=nil;error(accepted)end"
        rejected = f"            if {flow}.pending==p then {flow}.pending=nil end"
        edits.extend([
            (anchor, "        mod.driver115.tag(p,i)\n"
             f'        if not mod.driver115.offer(p,"{route}",i) then return false end\n'
             f"        {flow}.pending=p"),
            (rejected, rejected + "\n            mod.driver115.cancel_receipt(p) -- " + route),
            (error, f"        if not ok then\n            if {flow}.pending==p then {flow}.pending=nil end\n"
             "            if mod.wb14.weapon_sdk.submit_failed(p.wb14_receipt) then return false end\n"
             "            error(accepted)\n        end"),
            (f'boost.pay(p,"{route}")', f'boost.pay(p,"{route}",wb14_entry_proof)'),
        ])
    return cb.edit(text, edits)


def single_press_draw(text):
    """Share the checked non-forced draw call. Never retry an attack or a rejected draw."""
    begin = "    function d.begin_draw(h,w,s,now)\n"
    start = text.index(begin)
    setup = text[text.index("        local id=ValueType.new(api.action_id)", start):
                 text.index("        local r={generation=", start)]
    send = text[text.index("        d.requesting=true", start):
                text.index("    end\n\n    function d.step_draw", start)]
    gate = text[text.index("        if sample then return end", start):
                text.index('        local mode=w:call("get_Mode")', start)]
    assert "id:set_field" in setup and "id,false)" in send and "unconfirmed_draw" in gate
    return cb.edit(text, [
        (setup, '        local run_stop=s.index==11 and type(s.action)=="string"\n'
                '            and s.action:match("([^.]+)$")=="cRunStop"\n'),
        ("        d.drawing=r\n", "        r.run_stop=run_stop;d.drawing=r\n"
         "        st.carrier=nil;st.attack_from=nil\n"),
        (send, "        send_draw(h,r)\n"),
        (begin, "    local function send_draw(h,r)\n" + setup + send + "    end\n" + begin),
        (gate, source("player/wp09_one_press")),
    ])


def standalone_charge_blade(text):
    """One authenticated wound callback for all WB14 owners. Keep CB clash proof."""
    start = text.index("    function rewards.scar_before(args)")
    old_wound = text[start:text.index("    function rewards.clash_enter(index)", start)]
    start = text.index("    function boost.hit(h,hit)")
    checks = text[text.index('        if not mod.same(hit:get_field("<AttackOwner>k__BackingField")', start):
                  text.index('        local id=hit:get_field("<AttackIndex>k__BackingField")', start)]
    assert 'attack:get_field("_WeaponType")~=9' in checks and 'tag:find("Shell"' in checks
    limit = "duration<=DEV.boost_seconds*DEV.boost_skill_rate_limit"
    assert text.count(limit) == 2
    text = single_press_draw(text.replace(limit, limit + "+30"))
    return cb.edit(text, [
        ("pcall(json.load_file,mod.CONFIG_FILE)", "pcall(mod.wb14.read_optional_json,mod.CONFIG_FILE)"),
        ("pcall(json.load_file,boost.state_file)", "pcall(mod.wb14.read_optional_json,boost.state_file)"),
        (old_wound, source("player/wp09_recovery")),
        ("    function boost.hit(h,hit)\n",
         "    function boost.hit(h,hit)\n"
         "        if not mod.wb14.live(h) or not mod.wb14.live(hit) or not mod.wb14.live(mod.cache.hunter) then return end\n"),
        (checks, "        -- The shared contact validator owns attack, target and weapon checks.\n"),
        ('boost.hit_awarded=boost.hit_awarded+points;boost.add(points,"hits")',
         'if mod.wb14.recovery.hit(boost,h,hit,points) then boost.hit_awarded=boost.hit_awarded+points\n'
         '        else boost.hit_seen[index]=nil end'),
        ('function boost.reward(points) -- WB14 reserve only\n        return mod.wb14.rules.reward(boost.add,points)',
         'function boost.reward(points)\n        return mod.wb14.recovery.clash(boost,points)'),
        ('or (kind~="wound"and kind~="clash")or type(event_id)', 'or kind~="clash"or type(event_id)'),
        ('duration_schema=1,duration=boost.duration(),',
         'duration_schema=1,duration=boost.duration(),recovery_count=s.recovery_count or 0,'),
        ('            s.reserve=saved.reserve;s.remaining=saved.remaining;s.duration=duration',
         '            s.reserve=saved.reserve;s.remaining=saved.remaining;s.duration=duration\n'
         '            local count=saved.recovery_count\n'
         '            s.recovery_count=boost.finite(count) and count>=0 and count<=3 and count%1==0 and count or 3'),
    ])


def charge_blade(data, standalone=False):
    """Start at the pinned CB07 bytes. Preserve all combat and payment sites."""
    assert cb.sha(data) == cb.AFTER[ENGINE]
    old = data.decode().replace("\r\n", "\n")

    def section(a, b):
        pos = old.index(a)
        return old[pos:old.index(b, pos)]

    new = cb.edit(old, [
        ("mod.wb14=_G.WB14_HOST\n",
         "mod.wb14=_G.WB14_HOST\n"
         'assert(mod.wb14 and mod.wb14.checked_layer and mod.wb14.checked_item and mod.wb14.player_attached '
         'and mod.wb14.input_weapon_is_current and mod.wb14.driver_input and mod.wb14.driver_input.shield '
         'and mod.wb14.arm_events and mod.wb14.arm_events.bind_cb and mod.wb14.weapon_sdk '
         'and mod.wb14.weapon_sdk.version==mod.wb14.VERSION and mod.wb14.VERSION=="'
         + VERSION + '" and mod.wb14.PLAYER_BUILD==' + json.dumps(STANDALONE_BUILD if standalone else PLAYER_BUILD)
         + ',"WB14 L0 player mismatch")\n'
         "mod.player_build=mod.wb14.PLAYER_BUILD\n"
         "mod.wb14_effect_bridge=mod.wb14.arm_events\n"
         "mod.player_version=mod.wb14.VERSION\nlocal wb14_entry_proof={}\n"),
        ('local UI_FONT = "ChargeBladeUI-v203.ttf"', f'local UI_FONT = "{Path(player_font.FONT).name}"'),
        # The engine's unresolved pad map uses literal question marks. Keep
        # real labels, cached bindings and combat HUD keycaps unchanged.
        (section("                imgui.text(string.format(t.pad_boost_hint,",
                 '                for _,key in ipairs({"followup_hold"'),
         '                local function mapping(kind)\n'
         '                    local hint=mod.hud.pad_hint(kind,mod.hud.pad_style())\n'
         '                    if hint=="" or hint:find("?",1,true) then\n'
         '                        return t==mod.UI.zh and "键位不可用" or "Mapping unavailable"\n'
         '                    end\n'
         '                    return hint\n'
         '                end\n'
         '                imgui.text(string.format(t.pad_boost_hint,mapping("neutral")))\n'
         '                imgui.text(string.format(t.pad_driver_hint,mapping("driver")))\n'),
        (section("        local cps,ranges={},{}", "    end\n    local function save_config()"),
         "        mod.font=mod.wb14.ui.load_font()\n"
         "        boost.font_ranges=mod.wb14.ui.font_ranges\n"),
        ('and host.active_plugin.engine==mod and same(h,mod.cache.hunter)',
         'and host.active_plugin.engine==mod and same(h,mod.cache.hunter) and host.input_weapon_is_current(h)'),
        ('    function driver.key_owner(s)\n        if not s.g_restart then return true end',
         '    function driver.key_owner(s)\n        if not s.g_restart then return mod.wb14.player_attached(s.hunter) end'),
        # Keep the energy dial and phials. Remove even the inactive old main
        # gauge and its sprite loader, including during editing and warmup.
        (section('        for _,name in ipairs({"frame","core_cool"', "        hud.loading={files=files,bank={},fonts={}}"),
         '        for _,name in ipairs({"energy_frame","energy_rim","energy_ready"})do load(name)end\n'
         "        for _,colour in ipairs(colours)do for i=1,64 do load(names.energy[colour][i])end end\n"
         "        for _,name in ipairs(fx.energy_exit)do load(name)end\n"),
        ('    local PREFIX="WB14_HUD/"\n    local CB_PREFIX="WB14_HUD_CB/"', '    local CB_PREFIX="WB14_HUD_CB/"'),
        ('                local dir=(name:sub(1,7)=="energy_" or name:sub(1,14)=="fx_energy_exit") and CB_PREFIX or PREFIX',
         '                local dir=CB_PREFIX'),
        (section("            local main=mod.wb14.presentation.cb_main(", '            hud.phials.draw(v,p,hud.editing("phials"))'),
         "            motion.hide() -- the host owns the only main gauge\n"),
        ('        local n=count(m);local part,previous_path',
         '        assert(mod.wb14.live(m) and mod.wb14.checked_layer(m,0),"Missing motion layer")\n'
         '        local n=count(m);local part,previous_path'),
        ('            local d=m:call("getDynamicMotionBank",slot);local previous=resource_path(d)',
         '            assert(count(m)==n,"Changed bank list")\n'
         '            local d=m:call("getDynamicMotionBank",slot);local previous=mod.wb14.live(d) and resource_path(d)'),
        ('            m:call("setDynamicMotionBankCount",n+1);m:call("setDynamicMotionBank",n,d)',
         '            assert(count(m)==n,"Changed bank capacity")\n'
         '            m:call("setDynamicMotionBankCount",n+1)\n'
         '            assert(count(m)==n+1,"Bank allocation refused")\n'
         '            m:call("setDynamicMotionBank",n,d)'),
        ('    function banks.detach(p)\n        local n=count(p.motion)',
         '    function banks.detach(p)\n'
         '        if not mod.wb14.live(p.motion) or not mod.wb14.live(p.dynamic) then return end\n'
         '        local n=count(p.motion)'),
        ('            if mod.same(p.motion:call("getDynamicMotionBank",slot),p.dynamic)then',
         '            if count(p.motion)~=n then return end\n'
         '            if mod.same(p.motion:call("getDynamicMotionBank",slot),p.dynamic)then'),
    ])
    new, n = re.subn(r"""(mod\.cache\.motion|motion|m):call\(["']getLayer["'],(0|3|slot)\)""",
                     r"mod.wb14.checked_layer(\1,\2)", new)
    assert n == 25 and not re.search(r"""call\(["']getLayer["']""", new)
    new = guard_collections(new)
    for token in ("boost.policy.pay(", "boost.pay(", "changeActionRequest", "sdk.hook",
                  "set_native_field(", "changeMotion(", "bracer_fx.ignite(", "bracer_fx.post("):
        assert old.count(token) == new.count(token), token
    new = receipt_driver(draw_driver(new))
    for token in ("boost.policy.pay(", "boost.pay(", "sdk.hook", "bracer_fx.ignite("):
        assert old.count(token) == new.count(token), token
    assert new.count("changeActionRequest") == old.count("changeActionRequest") + 1
    # Transfer this one native registration to the player host. The original
    # CB pre/post pair remains intact, including its independent action effects.
    registration = 'sdk.hook(mod.bind_method("app.cHunterEffect","update(app.HunterCharacter)"),'
    new = cb.edit(new, [(registration, "mod.wb14_effect_bridge.bind_cb(mod,")])
    assert new.count("sdk.hook(") + 1 == old.count("sdk.hook(")
    assert source("player/hunter_effect").count("sdk.hook(") == 1
    assert "WB14_HUD/" not in new
    if standalone:
        new = standalone_charge_blade(new)
    anchor = "mod.player_build=mod.wb14.PLAYER_BUILD\n"
    new = cb.edit(new, [(anchor, anchor + f'mod.font_glyphs="{player_font.glyphs(new)}"\n')])
    return new.replace("\n", "\r\n").encode("utf8")


def original_files(path):
    if path.stat().st_size != 43403111:
        raise ValueError("Expected the original Ascendance Long Sword 1.20 FMM archive")
    data = path.read_bytes()
    if cb.sha(data) != ORIGINAL:
        raise ValueError("Ascendance 1.20 SHA-256 mismatch")
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        locked = {p.removeprefix("Ascendance Long Sword/"): cb.sha(z.read(p))
                  for p in z.namelist() if not p.endswith("/")}
    assert len(locked) == 36 and sum(p.endswith(".json") for p in locked) == 28
    return locked


def catalog(template, standalone=False):
    if template.stat().st_size != 6208:
        raise ValueError("Expected the original 1.20-compatible wp00_eua.user.3 template")
    blob = template.read_bytes()
    if standalone and cb.sha(blob) == CATALOG:
        return blob
    if cb.sha(blob) != TEMPLATE:
        raise ValueError("Retail catalog template SHA-256 mismatch")
    old = "Art/VFX/EffectProvider/Weapon/it00/epvr_it00.pfb".encode("utf-16le")
    new = RESOURCES[0].removeprefix("natives/stm/").removesuffix(".18").encode("utf-16le")
    assert len(old) == len(new) and blob.count(old) == 2
    result = blob.replace(old, new)
    assert cb.sha(result) == CATALOG
    return result


def public_engine(blob):
    # Only the CB controller preset differs between these two donor engines.
    src = blob.decode().replace("\r\n", "\n")
    result = cb.edit(src, [
        ("lb~=nil and on(pad,lb),on(pad,primary),on(pad,secondary))",
         'lb~=nil and on(pad,lb),on(pad,primary),on(pad,secondary),"wp09")'),
        ('        if preset==3 then return {"-"} end\n        local id=kind..":"',
         '        if preset==3 then return {"-"} end\n        if preset==4 then return {"Custom"} end\n        local id=kind..":"'),
    ]).replace("\n", "\r\n").encode()
    assert cb.sha(result) == cb.ENGINE_SHA
    return result


def inputs(donor, original=None, standalone=False):
    # Verify the complete donor *before* inspecting a name or inflating data.
    # No third-party script is executed. The host comes entirely from source.
    expected = {60568158: cb.HUD_SHA, 40141587: PUBLIC}.get(donor.stat().st_size)
    if not expected:
        raise ValueError("Expected a verified HUD02 or v1.2.2-test ZIP")
    data = donor.read_bytes()
    if cb.sha(data) != expected:
        raise ValueError("Resource donor SHA-256 mismatch")
    if standalone and expected != PUBLIC:
        raise ValueError("Standalone needs the verified WB14 v1.2.2-test shared assets")
    locked = original_files(original) if original else None
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        names = z.namelist()
        assert len(names) == len(set(p.casefold() for p in names))
        # HUD02 is a pinned WB14 resource donor, never a source of provider files.
        if expected == cb.HUD_SHA and locked:
            frozen = Path(__file__).resolve().parent / "installer/ascendance-1.15.sha256"
            pins = frozen.read_text("utf8")
            assert cb.sha(pins.encode()) == "7aedef6ff397ffdce44e18f7a013b44192c8474b2f3b12ce9454be7ac84c86cf"
            for line in pins.splitlines():
                digest, name = line.split("  ", 1)
                assert cb.sha(z.read(name)) == digest
            assert len(locked) == 36
        selected = sorted(p for p in names if p in RESOURCES or p.startswith(FOLDERS))
        assert all(p.startswith(("natives/stm/", "reframework/")) and ".." not in p for p in selected)
        files = {p: z.read(p) for p in selected}
        baseline_engine = z.read(ENGINE)
        if expected == PUBLIC:
            baseline_engine = public_engine(baseline_engine)
            files[RESOURCES[0]] = z.read(RESOURCES[0].replace("l0_bracer115/", ""))
            assert len(files) == 242 and RESOURCES[1] not in files
            if standalone:
                assert cb.sha(files[RESOURCES[0]]) == player_shared.PROVIDER_SHA
                media = player_media.from_fmm(original) if original else player_media.cached(player_media.CACHE)
                additions = player_shared.collect(z, files[RESOURCES[0]], source("player/hud"), media)
                assert not files.keys() & additions.keys()
                files.update(additions)
    assert not locked or not (set(files) | {MAIN, ENGINE, RESOURCES[1]}).intersection(locked)
    return files, player_scripts(baseline_engine, standalone), expected


def player_scripts(baseline_engine, standalone):
    # Reproduce the complete CB07 engine chain without consulting the old host.
    assert cb.sha(baseline_engine) == cb.ENGINE_SHA
    driver = cb.add_driver(baseline_engine)
    assert cb.sha(driver) == cb.DRIVER_PAIR[ENGINE]
    ref = cb.remove_duplicate_fx(driver)
    assert cb.sha(ref) == cb.CB06[ENGINE]
    engine = cb.wire_effects(cb.add_gesture(ref))
    return {MAIN: host(standalone), ENGINE: charge_blade(engine, standalone)}


def assemble(donor, original=None, template=None, standalone=False):
    files, scripts, expected = inputs(donor, original, standalone)
    if expected == PUBLIC and not template:
        raise ValueError("The public build requires --hud-template wp00_eua.user.3")
    if template:
        files[RESOURCES[1]] = catalog(template, standalone)
    assert set(RESOURCES).issubset(files) and cb.sha(files[RESOURCES[1]]) == CATALOG
    if standalone:
        gear = player_arm.from_fmm(original) if original else player_arm.cached(player_arm.CACHE)
        assert not gear.keys() & files.keys()
        files.update(gear)
        assert player_shared.CATALOG_FILE not in files
        files[player_shared.CATALOG_FILE] = player_shared.private_catalog(files[RESOURCES[1]])
        assert player_shared.ARM_CATALOG_FILE not in files
        files[player_shared.ARM_CATALOG_FILE] = player_shared.arm_catalog(files[RESOURCES[1]])
        assert player_shared.resource_names() <= files.keys()
    assert len(files) == 243 + (len(player_shared.resource_names()) if standalone else 0)
    files[player_font.FONT] = player_font.build(files[player_font.FONT], scripts)
    files.update(scripts)
    files.update(player_registry.extra_assets(ROOT, files))
    assert not any(p.lower().endswith((".dll", ".pak", ".json", ".toml", ".exe")) for p in files)
    if standalone:
        files["modinfo.ini"] = (f"name=WB14 L0 Standalone\nversion={STANDALONE_BUILD}\nauthor=WB14 contributors\n"
                                "description=Charge Blade and Insect Glaive. Requires REFramework with Loose File Loader. "
                                "Optional D2D for numbers and the Charge Blade overlay. "
                                "Optional original Ascendance Long Sword 1.20.\n").encode()
        return files, scripts
    files["modinfo.ini"] = (f"name=WB14 L0 Player\nversion={PLAYER_BUILD}\nauthor=WB14 contributors\n"
                            "description=Charge Blade and Insect Glaive. Requires the original Ascendance Long Sword 1.20, REFramework and D2D.\n").encode()
    return files, scripts


def archive(files):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        for p, blob in sorted(files.items()):
            info = zipfile.ZipInfo(p, (2026, 12, 17, 0, 0, 0))
            info.create_system = 0
            z.writestr(info, blob, compress_type=zipfile.ZIP_DEFLATED)
    data = buf.getvalue()
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        assert z.namelist() == sorted(files) and all(z.read(k) == v for k, v in files.items())
    return data


def make(path, original=None, out=OUT, template=None, standalone=False):
    files, scripts = assemble(path, original, template, standalone)
    if standalone:
        packages = {f"WB14-L0-{STANDALONE_BUILD}.zip": archive(files)}
        manifest = dict(version=VERSION, player_build=STANDALONE_BUILD, standalone=True,
                        compatible_donors=[PUBLIC], optional_ascendance=ORIGINAL,
                        arm_assets=player_arm.CACHE_SHA,
                        media_assets=player_media.CACHE_SHA,
                        packages=cb.hashes(packages), files=cb.hashes(files),
                        shared_resources=sorted(player_shared.resource_names()))
        return write_packages(packages, manifest, out)
    packages = {f"WB14-L0-{PLAYER_BUILD}.zip": archive(files)}
    # The HUD02 patch replaces the pair and its font, never any 1.20 file.
    patch = {**scripts, player_font.FONT: files[player_font.FONT]}
    before = {**cb.BEFORE, player_font.FONT: player_font.BASE_SHA}
    assert set(before) == set(patch)
    if not any(b.get("assets") for b in player_registry.BINDINGS.values()):
        packages[f"WB14-L0-{PLAYER_BUILD}-HUD02-update.zip"] = archive(patch)
    hashes = cb.hashes(packages)
    manifest = dict(version=VERSION, player_build=PLAYER_BUILD, compatible_donors=[cb.HUD_SHA, PUBLIC], required_ascendance=ORIGINAL,
                    packages=hashes, before=before, after=cb.hashes(patch), files=cb.hashes(files))
    return write_packages(packages, manifest, out)


def write_packages(packages, manifest, out):
    folder = out / next(iter(manifest["packages"].values()))[:12]
    folder.mkdir(exist_ok=True, parents=True)
    packages[MANIFEST] = (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode()
    for name, blob in packages.items():
        target = folder / name
        if not target.exists():
            with target.open("xb") as f:
                f.write(blob)
        if target.read_bytes() != blob:
            raise FileExistsError(f"Conflicting output at {target}")
    return folder
