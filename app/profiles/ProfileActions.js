// One active layout in the regular Home keys. Park inactive layouts with their owners.
function save(index, name, image) {
    var people=profiles.slice(), person=Object.assign({},people[index] || {},{name:name,image:image});
    if (index<0) {
        people.push(person);
        index=people.length-1;
    } else people[index]=person;
    if (!setPref("profiles",people)) return -1;
    if (settings.open) refreshSettings();
    return index;
}

function askDelete(index) {
    if (index<0 || !profiles[index]) return;
    var person=profiles[index];
    confirmDialog.prepare(Ui.text("Delete Profile"),index===0 ?
        Ui.text("Deleting the default profile will also delete all managed profiles and their Home Screen layouts. Your Home Screen will keep the default profile’s layout.") :
        Ui.text("This will delete the profile for %1 and its Home Screen layout.",person.name),
        Ui.text("Delete"),"destructive",function(){
            if (profiles[index]!==person || currentSettingsPage!=="profile:"+index) return;
            select(index===0 || activeProfile===index ? 0 : activeProfile,index);
        });
    confirmDialog.present(false);
}

function select(index,remove) {
    var deleting=remove>=0 && !!profiles[remove];
    if ((!deleting && index===activeProfile) || !profiles[index]) return;
    if (editing) finishEditing();
    if (folderGrid.shown) folderGrid.shown=false;
    var people=profiles.slice();
    var switching=index!==activeProfile;
    var rearrange=false;
    var updated=Object.assign({},Store.get("prefs",{}),{profiles:people,activeProfile:index});
    var values={prefs:updated};
    if (switching) {
        var next=people[index].layout || {};
        var current={
            order:Store.get("order",[]), hidden:Store.get("hidden",[]),
            seen:Store.get("seen",{}), folders:prefs.folders || []
        };
        rearrange=JSON.stringify(current)!==JSON.stringify({
            order:next.order || [], hidden:next.hidden || [], seen:next.seen || {}, folders:next.folders || []
        });
        if (!deleting) people[activeProfile]=Object.assign({},people[activeProfile],{layout:current});
        people[index]=Object.assign({},people[index]);
        delete people[index].layout;
        updated.folders=next.folders || [];
        values.order=next.order || [];
        values.hidden=next.hidden || [];
        values.seen=next.seen || {};
    }
    if (deleting && remove===0) {
        // Leave the default Home layout in the shared keys after removing its owner.
        people.length=0;
    } else if (deleting) {
        people.splice(remove,1);
        if (index>remove) updated.activeProfile--;
    }
    if (!Store.switchLayout(values)) {
        confirmDialog.alert(Ui.text("Switch Profile"),Ui.text("Try again later."));
        return;
    }
    prefs.profiles=people;
    prefs.activeProfile=updated.activeProfile;
    prefs.folders=updated.folders;
    if (switching && surface) {
        if (rearrange) {
            // Only a local Control Center over Home exposes the old layout.
            var animate = controlCenter.opened && !away && !externalCenter && !settings.open &&
                          !pickerOpen && !recentTasks.visible && !appMotion.drawsCard && !saver.playing;
            AppInventory.updateApps(animate, null, true);
        } else if (apps.length) openAt(0);
    }
    if (deleting) settingsKey(Qt.Key_Back,true);
    else if (settings.open) refreshSettings();
}
