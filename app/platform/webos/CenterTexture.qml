import QtQuick 2.9
import "../../design/materials/BackdropRegion.js" as Region
import "center" 1.0 as Live

Live.CenterFeed {
    columns: Region.columns
    interval: Region.interval
}
