.pragma library
.import "PinyinData.js" as Pinyin

// Qt 5 lacks Intl.Collator. Fold Latin accents and compare Chinese app names by pinyin.
function reading(character) {
    var offset = 2 * (character.charCodeAt(0) - 0x3400);
    var index = Pinyin.alphabet.indexOf(Pinyin.packed.charAt(offset)) * 64 +
                Pinyin.alphabet.indexOf(Pinyin.packed.charAt(offset + 1));
    return Pinyin.syllables[index] || character;
}

function key(title) {
    var name = title.trim().toLowerCase().replace(/ß/g, 'ss');
    if (name.normalize) name = name.normalize('NFKD').replace(/[\u0300-\u036f]/g, '');
    return name.replace(/[\u3400-\u4dbf\u4e00-\u9fff]/g, reading);
}
