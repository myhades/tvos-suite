.pragma library

var cameraIcons = [
    ["video.fill", "Video Camera"],
    ["web.camera.fill", "Indoor Camera"],
    ["video.doorbell.fill", "Video Doorbell"]
];

var accessoryTypes = {
    light: {label: "Light", fill: "#fff0bc", ink: "#705100", icons: [
        ["accessory-light-bulb", "Light Bulb"], ["accessory-light-bulb-2", "Globe Bulb"],
        ["accessory-led", "LED Bulb"], ["accessory-wide-led", "Wide LED Bulb"],
        ["accessory-desk-lamp", "Desk Lamp"], ["accessory-table-lamp", "Table Lamp"],
        ["accessory-floor-lamp", "Lamp"], ["accessory-ceiling-light", "Ceiling Light"],
        ["accessory-chandelier", "Chandelier"], ["accessory-recessed-light", "Recessed Light"],
        ["accessory-recessed-lights", "Recessed Lights"], ["accessory-light-strip", "Light Strip"],
        ["accessory-light-panel", "Light Panel"], ["accessory-light-ribbon", "Light Ribbon"],
        ["accessory-cylinder-light", "Cylindrical Light"]
    ]},
    switch: {label: "Switch", fill: "#fff0bc", ink: "#705100", icons: [
        ["accessory-switch", "Wall Switch"], ["accessory-switch-2", "Toggle Switch"]
    ]},
    outlet: {label: "Outlet", fill: "#fff0bc", ink: "#705100", icons: [
        ["accessory-outlet-a", "Type A Outlet"], ["accessory-outlet-b", "Type B Outlet"],
        ["accessory-outlet-c", "Type C Outlet"], ["accessory-outlet-g", "Type G Outlet"],
        ["accessory-outlet-i", "Type I Outlet"], ["accessory-outlet-k", "Type K Outlet"],
        ["accessory-outlet-n", "Type N Outlet"], ["accessory-power-strip", "Power Strip"]
    ]},
    fan: {label: "Fan", fill: "#dcf2fa", ink: "#215b74", icons: [
        ["accessory-desk-fan", "Desk Fan"], ["accessory-floor-fan", "Floor Fan"],
        ["accessory-ceiling-fan", "Ceiling Fan"], ["accessory-ceiling-fan-light", "Ceiling Fan with Light"]
    ]},
    television: {label: "TV", fill: "#e8e9ed", ink: "#3d3d44", icons: [
        ["accessory-tv", "TV"], ["accessory-receiver", "AV Receiver"],
        ["accessory-set-top-box", "Media Box"], ["accessory-streaming-stick", "Streaming Stick"]
    ]},
    speaker: {label: "Speaker", fill: "#e5e9ff", ink: "#413982", icons: [
        ["hifispeaker.fill", "Speaker"], ["hifispeaker.2.fill", "Stereo Speakers"]
    ]},
    air_purifier: {label: "Air Purifier", fill: "#dcf2fa", ink: "#215b74", icons: [
        ["accessory-air-purifier", "Air Purifier"]
    ]},
    humidifier: {label: "Humidifier", fill: "#dcf2fa", ink: "#215b74", icons: [
        ["accessory-humidifier", "Humidifier"], ["accessory-dehumidifier", "Dehumidifier"]
    ]}
};

var sceneIcons = [
    ["bed.double.fill", "Bed"],
    ["sofa.fill", "Sofa"],
    ["chair.lounge.fill", "Armchair"],
    ["house.fill", "Home"],
    ["building.2.fill", "Apartment Building"],
    ["oven.fill", "Oven"],
    ["fork.knife", "Meal"],
    ["cup.and.saucer.fill", "Coffee"],
    ["frying.pan.fill", "Frying Pan"],
    ["sink.fill", "Sink"],
    ["bathtub.fill", "Bathtub"],
    ["book.closed.fill", "Closed Book"],
    ["book.fill", "Book"],
    ["paintpalette.fill", "Palette"],
    ["paintbrush.fill", "Wide Paintbrush"],
    ["paintbrush.pointed.fill", "Paintbrush"],
    ["ruler.fill", "Ruler"],
    ["gamecontroller.fill", "Game Controller"],
    ["die.face.5.fill", "Dice"],
    ["theatermasks.fill", "Theater"],
    ["puzzlepiece.fill", "Puzzle"],
    ["metronome.fill", "Metronome"],
    ["pianokeys", "Piano"],
    ["tuningfork", "Tuning Fork"],
    ["binoculars.fill", "Binoculars"],
    ["film.fill", "Film"],
    ["play.rectangle.fill", "Movie"],
    ["birthday.cake.fill", "Birthday Cake"],
    ["popcorn.fill", "Popcorn"],
    ["wineglass.fill", "Wine"],
    ["ticket.fill", "Cinema Ticket"],
    ["guitars.fill", "Guitars"],
    ["fireplace.fill", "Fireplace"],
    ["moon.stars.fill", "Moon and Stars"],
    ["moon.fill", "Moon"],
    ["sun.horizon.fill", "Horizon"],
    ["sunrise.fill", "Sunrise"],
    ["sunset.fill", "Sunset"],
    ["sun.max.fill", "Sun"],
    ["cloud.rain.fill", "Rain"],
    ["drop.fill", "Water Drop"],
    ["wind", "Wind"],
    ["flame.fill", "Flame"],
    ["snowflake", "Snowflake"],
    ["thermometer.medium", "Thermometer"],
    ["umbrella.fill", "Umbrella"],
    ["leaf.fill", "Leaf"],
    ["cloud.fill", "Cloud"],
    ["figure.run", "Running"],
    ["figure.dance", "Dancing"],
    ["figure.mind.and.body", "Meditation"],
    ["figure.pool.swim", "Swimming"],
    ["figure.walk", "Walking"],
    ["figure.roll.runningpace", "Wheelchair Racing"],
    ["figure.indoor.cycle", "Indoor Cycling"],
    ["figure.elliptical", "Elliptical"],
    ["figure.jumprope", "Jump Rope"],
    ["figure.step.training", "Step Training"],
    ["figure.walk.arrival", "Arrive Home"],
    ["figure.walk.departure", "Leave Home"],
    ["person.2.fill", "People"],
    ["baseball.fill", "Baseball"],
    ["basketball.fill", "Basketball"],
    ["dumbbell.fill", "Dumbbell"],
    ["football.fill", "American Football"],
    ["soccerball", "Soccer"],
    ["tennisball.fill", "Tennis"],
    ["volleyball.fill", "Volleyball"],
    ["speaker.wave.2.fill", "Speaker"],
    ["phone.fill", "Phone"],
    ["video.fill", "Video Camera"],
    ["alarm.fill", "Alarm Clock"],
    ["calendar", "Calendar"],
    ["clock.fill", "Clock"],
    ["envelope.fill", "Envelope"],
    ["hifispeaker.2.fill", "Stereo Speakers"],
    ["radio.fill", "Radio"],
    ["music.note", "Music"],
    ["person.crop.rectangle.fill", "Contact Card"],
    ["person.text.rectangle.fill", "ID Badge"],
    ["tv.and.hifispeaker.fill", "Home Theater"],
    ["tv.fill", "TV"],
    ["play.tv.fill", "Video Playback"],
    ["cart.fill", "Shopping Cart"],
    ["briefcase.fill", "Briefcase"],
    ["suitcase.fill", "Suitcase"],
    ["suitcase.cart.fill", "Luggage Cart"],
    ["keyboard.fill", "Keyboard"],
    ["lock.shield.fill", "Security"],
    ["lightbulb.fill", "Light Bulb"],
    ["lightbulb.slash.fill", "Light Bulb Off"],
    ["lamp.floor.fill", "Lamp"],
    ["scissors", "Scissors"],
    ["airplane", "Airplane"],
    ["car.fill", "Car"],
    ["heart.fill", "Heart"],
    ["dial.medium.fill", "Dial"],
    ["fan.fill", "Fan"],
    ["wrench.and.screwdriver.fill", "Tools"],
    ["lock.fill", "Lock"],
    ["trophy.fill", "Trophy"],
    ["chair.fill", "High Chair"],
    ["tshirt.fill", "T-Shirt"],
    ["balloon.2.fill", "Balloons"],
    ["flag.fill", "Flag"],
    ["sparkles", "Sparkles"],
    ["star.fill", "Star"],
    ["party.popper.fill", "Party"],
    ["microphone.fill", "Microphone"],
    ["wand.and.stars", "Magic Wand"],
    ["emoji.sunglasses", "Sunglasses Face"],
    ["emoji.hearts", "Face with Hearts"],
    ["emoji.heart.eyes", "Heart Eyes"],
    ["emoji.love.glasses", "Heart Glasses"],
    ["emoji.ghost", "Ghost"],
    ["emoji.skull", "Skull"],
    ["emoji.alien", "Alien"],
    ["emoji.unicorn", "Unicorn"],
    ["emoji.horse", "Horse"],
    ["emoji.snake", "Snake"],
    ["emoji.mouse", "Mouse"],
    ["emoji.pig", "Pig"],
    ["emoji.monkey", "Monkey"],
    ["emoji.cow", "Cow"],
    ["emoji.tiger", "Tiger"],
    ["emoji.ram", "Ram"],
    ["emoji.rabbit", "Rabbit"],
    ["emoji.dragon", "Dragon"],
    ["emoji.robot", "Robot"],
    ["emoji.space.invader", "Space Invader"],
    ["emoji.poo", "Pile of Poo"],
    ["emoji.dog", "Dog"],
    ["emoji.panda", "Panda"],
    ["emoji.cat", "Cat"],
    ["emoji.chicken", "Chicken"]
];

// Center pixels from the twelve swatches in IMG_5653.png, in screenshot order.
var colors = [
    ["#f4f3f5", "White"], ["#ec524d", "Red"], ["#f19848", "Orange"],
    ["#f9d848", "Yellow"], ["#68ce67", "Green"], ["#63d7c3", "Teal"],
    ["#6dd0fa", "Sky Blue"], ["#5fcfdd", "Cyan"], ["#3f8ff8", "Blue"],
    ["#707cf7", "Indigo"], ["#ca43ea", "Purple"], ["#eb4b63", "Pink"], ["#b08c6b", "Brown"]
];

// Keep existing colour selections from the earlier palettes.
var previousColors = {
    "#ff6269": "#ec524d", "#ff9f40": "#f19848", "#ffd166": "#f9d848",
    "#65d976": "#68ce67", "#64d9d4": "#63d7c3", "#67baff": "#3f8ff8",
    "#a99aff": "#707cf7", "#cf9cff": "#ca43ea", "#ff8fbd": "#eb4b63",
    "#ff4144": "#ec524d", "#ff9330": "#f19848", "#ffd600": "#f9d848",
    "#31d158": "#68ce67", "#00dac3": "#63d7c3", "#3cd3ff": "#6dd0fa",
    "#00d2e0": "#5fcfdd", "#0091ff": "#3f8ff8", "#6d7cff": "#707cf7",
    "#db33f2": "#ca43ea", "#ff375f": "#eb4b63", "#b78a66": "#b08c6b"
};

var notices = ["bell.fill", "checkmark.circle.fill", "exclamationmark.triangle.fill", "info.circle"];

function label(list, value) {
    for (var i = 0; i < list.length; ++i)
        if (list[i][0] === value) return list[i][1];
    return "";
}

function noticeSymbol(name) {
    if (notices.indexOf(name) >= 0 || label(sceneIcons, name) || label(cameraIcons, name))
        return name;
    return name && /[^\x20-\x7e]/.test(name) ? "" : "bell.fill";
}

function style(entity, preferences, camera, online) {
    var saved = preferences[entity.id] || {};
    var choices = camera ? cameraIcons : sceneIcons;
    var tint = previousColors[saved.color] || saved.color;
    return {
        id: entity.id,
        title: saved.name || entity.title || entity.id,
        originalTitle: entity.title || entity.id,
        symbol: label(choices, saved.icon) ? saved.icon : camera ? "video.fill" : "house.fill",
        tint: label(colors, tint) ? tint : colors[0][0],
        image: entity.image,
        stream: entity.stream,
        room: camera ? saved.room || "" : "",
        accessories: camera ? (entity.accessories || []).map(function(accessory) {
            return styleAccessory(accessory, preferences, online);
        }) : []
    };
}

function styleAccessory(entity, preferences, online) {
    var saved = preferences[entity.id] || {};
    var type = accessoryTypes[saved.type] ? saved.type : accessoryTypes[entity.type] ? entity.type : "switch";
    var appearance = accessoryTypes[type];
    var symbol = label(appearance.icons, saved.icon) ? saved.icon : appearance.icons[0][0];
    return {
        id: entity.id,
        title: saved.name || entity.title || entity.id,
        originalTitle: entity.title || entity.id,
        type: type,
        symbol: symbol,
        hasNativeStates: symbol.indexOf("accessory-") === 0,
        fill: appearance.fill,
        ink: appearance.ink,
        on: online !== false && entity.available !== false && typeof entity.on === "boolean" ? entity.on : null
    };
}

