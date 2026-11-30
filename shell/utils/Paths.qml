pragma Singleton

import QtQuick
import Quickshell
import AnoShell
import AnoShell.Config

Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string pictures: Quickshell.env("XDG_PICTURES_DIR") || `${home}/Pictures`
    readonly property string videos: Quickshell.env("XDG_VIDEOS_DIR") || `${home}/Videos`

    readonly property string data: `${Quickshell.env("XDG_DATA_HOME") || `${home}/.local/share`}/ano-shell`
    readonly property string state: `${Quickshell.env("XDG_STATE_HOME") || `${home}/.local/state`}/ano-shell`
    readonly property string cache: `${Quickshell.env("XDG_CACHE_HOME") || `${home}/.cache`}/ano-shell`
    readonly property string config: `${Quickshell.env("XDG_CONFIG_HOME") || `${home}/.config`}/ano-shell`

    readonly property string imagecache: `${cache}/imagecache`
    readonly property string notifimagecache: `${imagecache}/notifs`
    readonly property string wallsdir: Quickshell.env("ANOSHELL_WALLPAPERS_DIR") || absolutePath(GlobalConfig.paths.wallpaperDir)
    readonly property string recsdir: {
        const envDir = Quickshell.env("ANOSHELL_RECORDINGS_DIR");
        if (envDir)
            return envDir;
        const lang = (Quickshell.env("ANOSHELL_LANG") || Qt.locale().name || "").toLowerCase();
        return (lang.startsWith("fr") || videos.endsWith("/Vidéos"))
            ? `${videos}/ENREGISTREMENTS ECRAN`
            : `${videos}/Recordings`;
    }
    readonly property string libdir: Quickshell.env("ANOSHELL_LIB_DIR") || "/usr/lib/ano-shell"
    readonly property string sounds: `${Quickshell.env("XDG_CONFIG_HOME") || `${home}/.config`}/quickshell/ano-shell/assets/sounds`

    function toLocalFile(path: url): string {
        path = Qt.resolvedUrl(path);
        return path.toString() ? CUtils.toLocalFile(path) : "";
    }

    function absolutePath(path: string): string {
        return toLocalFile(path.replace(/~|(\$({?)HOME(}?))+/, home));
    }

    function shortenHome(path: string): string {
        return path.replace(home, "~");
    }
}
