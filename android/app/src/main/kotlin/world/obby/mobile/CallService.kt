package world.obby.mobile

/** Runs during a call. */
class CallService : ForegroundService(CallService) {
    companion object : State(CallService::class.java, 2, LEAVE)
}
