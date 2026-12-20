pragma Singleton
import QtQuick 2.9

QtObject {
    // This selects artwork only. Input handling and device selection live with the caller.
    readonly property var siriRemote3: ({
        expandDoorbell: 'tv', home: 'tv', controlCenter: 'tv',
        back: 'back', select: 'select',
        up: 'up', down: 'down', left: 'left', right: 'right',
        playPause: 'play-pause', siri: 'siri', voice: 'siri', power: 'power',
        volumeUp: 'volume-up', volumeDown: 'volume-down', mute: 'mute'
    })

    // MR25GA long presses use the same printed key as the corresponding short press.
    // This model opens Input Source by holding Home Hub and mutes by holding Volume Down.
    readonly property var lgMagic: ({
        expandDoorbell: 'home', home: 'home', back: 'back', voice: 'ai-voice', power: 'power',
        volumeUp: 'volume-up', volumeDown: 'volume-down', mute: 'volume-down',
        quickSettings: 'settings', settings: 'settings', allSettings: 'settings',
        homeHub: 'home-hub', inputSource: 'home-hub',
        channelUp: 'channel-up', channelDown: 'channel-down',
        guide: 'guide', channelList: 'guide',
        moreActions: 'more-actions', numberPad: 'more-actions',
        accessibility: 'accessibility', accessibilityShortcuts: 'accessibility'
    })

    function hintSource(action, preference) {
        return sourceFor(action, preference === "Siri Remote" ? "siri-3" : "lg-magic");
    }

    function sourceFor(action, remote) {
        if (remote === undefined) remote = 'lg-magic';
        var keys = remote === 'siri-3' ? siriRemote3 : remote === 'lg-magic' ? lgMagic : null;
        if (!keys || !Object.prototype.hasOwnProperty.call(keys, action)) return '';
        return Qt.resolvedUrl('../../assets/ui/remote/' + remote + '/' + keys[action] + (action === 'expandDoorbell' ? '.png' : '.svg'));
    }
}
