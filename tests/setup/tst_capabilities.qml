import QtQuick 2.9
import QtTest 1.2
import "../../app/setup" as Setup

TestCase {
    name: "SetupCapabilities"
    Component { id: flow; Setup.SetupFlow {} }

    function test_optionalPages() {
        for (var mask=0; mask<16; mask++) {
            var caps={home:!!(mask&1), privacy:!!(mask&2), companion:!!(mask&4), remote:!!(mask&8)};
            var f=flow.createObject(this,{capabilities:caps});
            f.reset("setup");
            var expected=["setup"];
            if (caps.home) expected.push("home");
            expected.push("profileCreated");
            if (caps.privacy) expected.push("privacy");
            expected.push("analytics","tmdb");
            if (caps.companion) expected.push("paired");
            expected.push("updates");
            if (caps.remote && caps.home) expected.push("remote");
            expected.push("done");
            for (var i=1;i<expected.length;i++) {
                if (f.step==="remote") f.cursor=1;
                f.confirm(true);
                if (expected[i]==="profileCreated") {
                    compare(f.step,"profileName");
                    // SetupWizard replaces the name page after saving the profile.
                    f.profileName="Ada";
                    f.visit("profileCreated",false,0,true);
                }
                compare(f.step,expected[i]);
            }
            var choices=f.choices("en","US");
            compare(choices.useHome,caps.home);
            compare(choices.privacy,caps.privacy);
            compare(choices.remote,caps.remote);
            compare(choices.analytics,"limited");
            for (i=expected.length-2;i>=0;i--) {
                f.previous();
                compare(f.step,expected[i]);
            }
            f.destroy();
        }
    }

    function test_skipProfile() {
        var f=flow.createObject(this,{profileName:"Ada",profileImage:"robot"});
        f.reset("profileName");
        f.cursor=1;
        f.confirm(false);
        compare(f.step,"privacy");
        compare(f.profileName,"");
        compare(f.profileImage,"");
        f.previous();
        compare(f.step,"profileName");
        compare(f.cursor,0);
        f.destroy();
    }

    function test_analyticsChoice() {
        var f=flow.createObject(this,{capabilities:{privacy:false,home:false}});
        f.reset("setup");
        f.confirm(false);
        compare(f.step,"profileName");
        f.cursor=1;
        f.confirm(false);
        compare(f.cursor,0);
        compare(f.choices("en","US").analytics,"off");
        f.confirm(false);
        compare(f.choices("en","US").analytics,"limited");
        f.previous();
        compare(f.cursor,0);
        f.cursor=1;
        f.confirm(false);
        compare(f.choices("en","US").analytics,"off");
        f.previous();
        compare(f.cursor,1);
        f.destroy();
    }

    function test_homeChooserOverridesDefaultAndRemote() {
        var f=flow.createObject(this,{capabilities:{homeChooser:true, home:true, remote:true, companion:false}});
        f.reset("setup");
        f.confirm(false);
        compare(f.step,"profileName");
        f.cursor=1;
        f.confirm(false);
        compare(f.step,"privacy");
        f.confirm(false);
        compare(f.step,"analytics");
        compare(f.cursor,0);
        f.confirm(false);
        compare(f.step,"tmdb");
        f.confirm(false);
        compare(f.step,"updates");
        f.confirm(false);
        compare(f.step,"done");
        verify(!f.choices("en","US").useHome && !f.choices("en","US").remote);
        f.destroy();
    }

    function test_notNowAndUnavailableTutorial() {
        for (var i=0;i<2;i++) {
            var f=flow.createObject(this,{capabilities:{privacy:false,companion:false}});
            f.reset("home");
            f.cursor=i;
            f.confirm(false);
            compare(f.step,"profileName");
            f.cursor=1;
            f.confirm(false);
            compare(f.step,"analytics");
            compare(f.cursor,0);
            f.confirm(false);
            compare(f.step,"tmdb");
            f.confirm(false);
            compare(f.step,"updates");
            f.tutorialAvailable=!!i;
            f.confirm(false);
            compare(f.step,"done");
            compare(f.useHome,!i);
            f.destroy();
        }
    }
}
