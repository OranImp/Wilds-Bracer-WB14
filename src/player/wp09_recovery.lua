    -- The player owns the only scar hook, including its attacker check.
    function rewards.install_wound()
        mod.wb14.recovery.install()
        stats.rewards.wound_ready=mod.wb14.stats.recovery.wound_ready
    end
    function rewards.wound_record(points,seconds)
        stats.rewards.wounds=stats.rewards.wounds+1
        stats.rewards.points=stats.rewards.points+points
        stats.rewards.seconds=stats.rewards.seconds+seconds
        stats.rewards.last={kind="wound",points=points,seconds=seconds,time=os.clock()}
        boost.pulse=.5;boost.dirty=true;mod.status_dirty=true
    end
