.pragma library
.import "../data/Catalog.js" as Cat

function staticItem(app) {
    var shelf = app.shelf || ['#3a3c46', '#0b0c0f'];
    return typeof shelf === 'string' ? { key: shelf, src: shelf } : { key: 'g:' + shelf.join(','), gradient: shelf };
}

function scene(app, slot, st, items, page, card, direction, showBrand) {
    var item = st === 'carousel' ? items[page % items.length] : st === 'row' ? items[Math.min(card, items.length - 1)] : null;
    var result = { appId: app.id, slot: slot, horizontal: direction !== 0, direction: direction,
                   item: item, style: st };
    if (item) {
        result.src = st === 'row' ? item.card : item.backdrop;
        result.key = app.id + '|' + st + '|' + result.src;
        if (st === 'row') result.items = items;
        else {
            result.logo = item.logo;
            result.pageIndex = page % items.length;
        }
    } else if (app.shelfIcon) {
        result.key = app.id + '|icon|' + app.shelfIcon + '|' + app.color;
        result.shelfIcon = app.shelfIcon;
        result.iconColor = app.color;
    } else if (app.brand && showBrand) {
        result.key = 'brand|' + app.id;
        result.mark = app.brand.mark;
        result.flatMark = !!app.brand.flatMark;
        result.darkSystemShelf = app.id === Cat.SETTINGS_ID || app.id === Cat.SEARCH_ID;
        result.gradient = app.brand.colors;
    } else {
        var art = staticItem(app);
        result.key = app.id + '|' + art.key;
        result.src = art.src;
        result.gradient = art.gradient;
    }
    return result;
}
