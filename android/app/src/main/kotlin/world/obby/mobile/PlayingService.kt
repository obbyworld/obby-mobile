package world.obby.mobile

/** Runs while a sound plays. */
class PlayingService : ForegroundService(PlayingService) {
    companion object : State(PlayingService::class.java, 1, STOP)
}
