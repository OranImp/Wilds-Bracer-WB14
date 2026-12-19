    -- Freeze the route before binding a container. The provider owns the
    -- original event IDs when present. Never try both routes or hot-switch.
    local audio_source=mod.bracer_source()
    if audio_source=="standalone" then
        BANKS.gauntlet={user="w14/sound/wb14_arm_v120.user",bank="sound/wwise/wb14_arm_v120.sbnk",id=0x1ee39660}
        BANKS.hud={user="w14/sound/wb14_hud_v120.user",bank="sound/wwise/wb14_hud_v120.sbnk",id=0xc68d6913}
        CUES.hud_open.trigger,CUES.hud_open.event=0x3d81c634,0xc7c18247
        CUES.hud_stock.trigger,CUES.hud_stock.event=0x0b8e69d7,0xde80560a
        CUES.hud_active.trigger,CUES.hud_active.event=0x17afc723,0xe34a053d
        CUES.hud_warn.trigger,CUES.hud_warn.event=0xa8db54c3,0x1ea2c6ed
        CUES.hud_end.trigger,CUES.hud_end.event=0x0a1a1395,0x06f92c8c
    end
    local function audio_current()
        return audio_source~="unknown" and mod.bracer_source()==audio_source
    end
    local function count(t,key)
        t[key]=(t[key] or 0)+1
    end
