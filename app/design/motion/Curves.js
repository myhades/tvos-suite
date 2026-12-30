.pragma library

// Settings depth transition shared by the tvOS text slider and passcode entry.
var settingsDepth = timingForSamples([0,70,120,190,245,305,365,430,480],
                                     [0,.04,.13,.32,.50,.70,.87,.976,1]);

// Interpolate the measured crossing times with a monotone cubic. Both end speeds are zero.
function timingForSamples(times, values) {
    var end = times.length - 1, duration = times[end], slopes = [0], curve = [];
    for (var i = 1; i < end; i++) {
        var before = (values[i] - values[i - 1]) / (times[i] - times[i - 1]);
        var after = (values[i + 1] - values[i]) / (times[i + 1] - times[i]);
        slopes.push(before * after > 0 ? 2 * before * after / (before + after) : 0);
    }
    slopes.push(0);
    for (var j = 0; j < end; j++) {
        var third = (times[j + 1] - times[j]) / 3;
        curve.push((times[j] + third) / duration, values[j] + third * slopes[j],
                   (times[j + 1] - third) / duration, values[j + 1] - third * slopes[j + 1],
                   times[j + 1] / duration, values[j + 1]);
    }
    return { duration: duration, curve: curve };
}
// Each segment has evenly spaced time controls, so its x coordinate is linear.
function progressAt(timing, time) {
    if (time <= 0) return 0;
    if (time >= 1) return 1;
    var curve = timing.curve, start = 0, value = 0;
    for (var i = 0; i < curve.length; i += 6) {
        var end = curve[i + 4];
        if (time <= end) {
            var u = (time - start) / (end - start), v = 1 - u;
            return v*v*v*value + 3*v*v*u*curve[i+1] + 3*v*u*u*curve[i+3] + u*u*u*curve[i+5];
        }
        start = end;
        value = curve[i + 5];
    }
    return 1;
}

function fromPoints(points) {
    var times = [], values = [];
    for (var i = 0; i < points.length; ++i) {
        times.push(points[i][0]);
        values.push(points[i][1]);
    }
    return timingForSamples(times, values);
}

// SwiftUI .blurReplace removal, default withAnimation, tvOS 27.2.
// Median white level over black across four 4K takes, converted to progress.
var blurRemoval = fromPoints([[0,0],[17,.024],[33,.067],[50,.145],[67,.204],
    [83,.294],[100,.367],[117,.443],[133,.514],[150,.573],[167,.627],
    [183,.682],[200,.722],[217,.765],[250,.824],[267,.851],[300,.894],
    [333,.925],[383,.957],[433,.976],[483,.988],[550,.995],[600,1]]);

// General, one row in either direction. The first sampled frame
// covers ~13% of a step. Keep the final pixel slow.
var listScroll = timingForSamples(
    [0, 17, 50, 100, 200, 300, 450, 600, 850],
    [0, .127, .307, .494, .734, .861, .946, .979, 1]);

// Home below the dock, Choose an Image and Choose Aerials start more softly.
// The first two cover ~42% at 100 ms and ~69% at 200 ms. The gallery
// resolves the tail. Aerials differs by at most .013 at its sampled times.
var gridScroll = timingForSamples(
    [0, 33, 67, 100, 200, 300, 433, 600, 867],
    [0, .112, .283, .42, .694, .837, .933, .98, 1]);

// Vertical travel of the second dependent row when Color Tint closes.
var rowCollapse = timingForSamples(
    [0, 17, 50, 83, 117, 150, 200, 250, 300],
    [0, .104, .353, .575, .732, .843, .928, .973, 1]);

// Appended rows were already in place on the next captured frame (18–75 ms).
// Allow a short reveal so interrupted changes can resume from their current state.
var rowReveal = timingForSamples([0, 17, 33, 50, 67], [0, .35, .72, .93, 1]);
