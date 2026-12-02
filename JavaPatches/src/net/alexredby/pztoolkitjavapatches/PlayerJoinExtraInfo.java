package net.alexredby.pztoolkitjavapatches;

import zombie.characters.IsoPlayer;
import zombie.network.IConnection;

/** Stable entry points for the reviewed native join call sites. */
public final class PlayerJoinExtraInfo {
    private PlayerJoinExtraInfo() { }

    public static synchronized boolean install() { return PlayerJoinExtraInfoLogic.install(); }

    public static void connected(IsoPlayer player, IConnection connection) {
        PlayerJoinExtraInfoLogic.connected(player, connection);
    }
}
