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

    function keyFor(action, preference) {
        var keys = preference === "Siri Remote" ? siriRemote3 : lgMagic;
        return Object.prototype.hasOwnProperty.call(keys, action) ? keys[action] : '';
    }

    function hintSource(action, preference) {
        var key = keyFor(action, preference);
        if (!key) return '';
        var remote = preference === "Siri Remote" ? "siri-3" : "lg-magic";
        var extension = key === 'home' || key === 'tv' ? '.png' : '.svg';
        return Qt.resolvedUrl('../../assets/ui/remote/' + remote + '/' + key + extension);
    }
}
