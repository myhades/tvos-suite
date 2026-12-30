.pragma library

// ISO alpha-2 keys with alpha-3 codes and CLDR names in the supported interface languages.
// Keep these local: the TV's Qt 5 JavaScript engine does not provide Intl.DisplayNames.
var countries = {
    AD: ["AND", "Andorra", "Andorra", "安道尔", "安道爾", "Andorra", "Andorre", "アンドラ"],
    AE: ["ARE", "United Arab Emirates", "Vereinigte Arabische Emirate", "阿拉伯联合酋长国", "阿拉伯聯合大公國", "Emiratos Árabes Unidos", "Émirats arabes unis", "アラブ首長国連邦"],
    AF: ["AFG", "Afghanistan", "Afghanistan", "阿富汗", "阿富汗", "Afganistán", "Afghanistan", "アフガニスタン"],
    AG: ["ATG", "Antigua & Barbuda", "Antigua und Barbuda", "安提瓜和巴布达", "安地卡及巴布達", "Antigua y Barbuda", "Antigua-et-Barbuda", "アンティグア・バーブーダ"],
    AI: ["AIA", "Anguilla", "Anguilla", "安圭拉", "安奎拉", "Anguila", "Anguilla", "アンギラ"],
    AL: ["ALB", "Albania", "Albanien", "阿尔巴尼亚", "阿爾巴尼亞", "Albania", "Albanie", "アルバニア"],
    AM: ["ARM", "Armenia", "Armenien", "亚美尼亚", "亞美尼亞", "Armenia", "Arménie", "アルメニア"],
    AO: ["AGO", "Angola", "Angola", "安哥拉", "安哥拉", "Angola", "Angola", "アンゴラ"],
    AQ: ["ATA", "Antarctica", "Antarktis", "南极洲", "南極洲", "Antártida", "Antarctique", "南極"],
    AR: ["ARG", "Argentina", "Argentinien", "阿根廷", "阿根廷", "Argentina", "Argentine", "アルゼンチン"],
    AS: ["ASM", "American Samoa", "Amerikanisch-Samoa", "美属萨摩亚", "美屬薩摩亞", "Samoa Americana", "Samoa américaines", "米領サモア"],
    AT: ["AUT", "Austria", "Österreich", "奥地利", "奧地利", "Austria", "Autriche", "オーストリア"],
    AU: ["AUS", "Australia", "Australien", "澳大利亚", "澳洲", "Australia", "Australie", "オーストラリア"],
    AW: ["ABW", "Aruba", "Aruba", "阿鲁巴", "荷屬阿魯巴", "Aruba", "Aruba", "アルバ"],
    AX: ["ALA", "Åland Islands", "Ålandinseln", "奥兰群岛", "奧蘭群島", "Islas Aland", "Îles Åland", "オーランド諸島"],
    AZ: ["AZE", "Azerbaijan", "Aserbaidschan", "阿塞拜疆", "亞塞拜然", "Azerbaiyán", "Azerbaïdjan", "アゼルバイジャン"],
    BA: ["BIH", "Bosnia & Herzegovina", "Bosnien und Herzegowina", "波斯尼亚和黑塞哥维那", "波士尼亞與赫塞哥維納", "Bosnia y Herzegovina", "Bosnie-Herzégovine", "ボスニア・ヘルツェゴビナ"],
    BB: ["BRB", "Barbados", "Barbados", "巴巴多斯", "巴貝多", "Barbados", "Barbade", "バルバドス"],
    BD: ["BGD", "Bangladesh", "Bangladesch", "孟加拉国", "孟加拉", "Bangladés", "Bangladesh", "バングラデシュ"],
    BE: ["BEL", "Belgium", "Belgien", "比利时", "比利時", "Bélgica", "Belgique", "ベルギー"],
    BF: ["BFA", "Burkina Faso", "Burkina Faso", "布基纳法索", "布吉納法索", "Burkina Faso", "Burkina Faso", "ブルキナファソ"],
    BG: ["BGR", "Bulgaria", "Bulgarien", "保加利亚", "保加利亞", "Bulgaria", "Bulgarie", "ブルガリア"],
    BH: ["BHR", "Bahrain", "Bahrain", "巴林", "巴林", "Baréin", "Bahreïn", "バーレーン"],
    BI: ["BDI", "Burundi", "Burundi", "布隆迪", "蒲隆地", "Burundi", "Burundi", "ブルンジ"],
    BJ: ["BEN", "Benin", "Benin", "贝宁", "貝南", "Benín", "Bénin", "ベナン"],
    BL: ["BLM", "St. Barthélemy", "St. Barthélemy", "圣巴泰勒米", "聖巴瑟米", "San Bartolomé", "Saint-Barthélemy", "サン・バルテルミー"],
    BM: ["BMU", "Bermuda", "Bermuda", "百慕大", "百慕達", "Bermudas", "Bermudes", "バミューダ"],
    BN: ["BRN", "Brunei", "Brunei Darussalam", "文莱", "汶萊", "Brunéi", "Brunei", "ブルネイ"],
    BO: ["BOL", "Bolivia", "Bolivien", "玻利维亚", "玻利維亞", "Bolivia", "Bolivie", "ボリビア"],
    BQ: ["BES", "Caribbean Netherlands", "Karibische Niederlande", "荷属加勒比区", "荷蘭加勒比區", "Caribe neerlandés", "Pays-Bas caribéens", "オランダ領カリブ"],
    BR: ["BRA", "Brazil", "Brasilien", "巴西", "巴西", "Brasil", "Brésil", "ブラジル"],
    BS: ["BHS", "Bahamas", "Bahamas", "巴哈马", "巴哈馬", "Bahamas", "Bahamas", "バハマ"],
    BT: ["BTN", "Bhutan", "Bhutan", "不丹", "不丹", "Bután", "Bhoutan", "ブータン"],
    BV: ["BVT", "Bouvet Island", "Bouvetinsel", "布韦岛", "布威島", "Isla Bouvet", "Île Bouvet", "ブーベ島"],
    BW: ["BWA", "Botswana", "Botsuana", "博茨瓦纳", "波札那", "Botsuana", "Botswana", "ボツワナ"],
    BY: ["BLR", "Belarus", "Belarus", "白俄罗斯", "白俄羅斯", "Bielorrusia", "Biélorussie", "ベラルーシ"],
    BZ: ["BLZ", "Belize", "Belize", "伯利兹", "貝里斯", "Belice", "Belize", "ベリーズ"],
    CA: ["CAN", "Canada", "Kanada", "加拿大", "加拿大", "Canadá", "Canada", "カナダ"],
    CC: ["CCK", "Cocos (Keeling) Islands", "Kokosinseln", "科科斯（基林）群岛", "科克斯（基靈）群島", "Islas Cocos", "Îles Cocos", "ココス(キーリング)諸島"],
    CD: ["COD", "Congo - Kinshasa", "Kongo-Kinshasa", "刚果（金）", "剛果（金夏沙）", "República Democrática del Congo", "Congo-Kinshasa", "コンゴ民主共和国(キンシャサ)"],
    CF: ["CAF", "Central African Republic", "Zentralafrikanische Republik", "中非共和国", "中非共和國", "República Centroafricana", "République centrafricaine", "中央アフリカ共和国"],
    CG: ["COG", "Congo - Brazzaville", "Kongo-Brazzaville", "刚果（布）", "剛果（布拉薩）", "Congo", "Congo-Brazzaville", "コンゴ共和国(ブラザビル)"],
    CH: ["CHE", "Switzerland", "Schweiz", "瑞士", "瑞士", "Suiza", "Suisse", "スイス"],
    CI: ["CIV", "Côte d’Ivoire", "Côte d’Ivoire", "科特迪瓦", "象牙海岸", "Côte d’Ivoire", "Côte d’Ivoire", "コートジボワール"],
    CK: ["COK", "Cook Islands", "Cookinseln", "库克群岛", "庫克群島", "Islas Cook", "Îles Cook", "クック諸島"],
    CL: ["CHL", "Chile", "Chile", "智利", "智利", "Chile", "Chili", "チリ"],
    CM: ["CMR", "Cameroon", "Kamerun", "喀麦隆", "喀麥隆", "Camerún", "Cameroun", "カメルーン"],
    CN: ["CHN", "China", "China", "中国", "中國", "China", "Chine", "中国"],
    CO: ["COL", "Colombia", "Kolumbien", "哥伦比亚", "哥倫比亞", "Colombia", "Colombie", "コロンビア"],
    CR: ["CRI", "Costa Rica", "Costa Rica", "哥斯达黎加", "哥斯大黎加", "Costa Rica", "Costa Rica", "コスタリカ"],
    CU: ["CUB", "Cuba", "Kuba", "古巴", "古巴", "Cuba", "Cuba", "キューバ"],
    CV: ["CPV", "Cape Verde", "Cabo Verde", "佛得角", "維德角", "Cabo Verde", "Cap-Vert", "カーボベルデ"],
    CW: ["CUW", "Curaçao", "Curaçao", "库拉索", "庫拉索", "Curazao", "Curaçao", "キュラソー"],
    CX: ["CXR", "Christmas Island", "Weihnachtsinsel", "圣诞岛", "聖誕島", "Isla de Navidad", "Île Christmas", "クリスマス島"],
    CY: ["CYP", "Cyprus", "Zypern", "塞浦路斯", "賽普勒斯", "Chipre", "Chypre", "キプロス"],
    CZ: ["CZE", "Czechia", "Tschechien", "捷克", "捷克", "Chequia", "Tchéquie", "チェコ"],
    DE: ["DEU", "Germany", "Deutschland", "德国", "德國", "Alemania", "Allemagne", "ドイツ"],
    DJ: ["DJI", "Djibouti", "Dschibuti", "吉布提", "吉布地", "Yibuti", "Djibouti", "ジブチ"],
    DK: ["DNK", "Denmark", "Dänemark", "丹麦", "丹麥", "Dinamarca", "Danemark", "デンマーク"],
    DM: ["DMA", "Dominica", "Dominica", "多米尼克", "多米尼克", "Dominica", "Dominique", "ドミニカ国"],
    DO: ["DOM", "Dominican Republic", "Dominikanische Republik", "多米尼加共和国", "多明尼加共和國", "República Dominicana", "République dominicaine", "ドミニカ共和国"],
    DZ: ["DZA", "Algeria", "Algerien", "阿尔及利亚", "阿爾及利亞", "Argelia", "Algérie", "アルジェリア"],
    EC: ["ECU", "Ecuador", "Ecuador", "厄瓜多尔", "厄瓜多", "Ecuador", "Équateur", "エクアドル"],
    EE: ["EST", "Estonia", "Estland", "爱沙尼亚", "愛沙尼亞", "Estonia", "Estonie", "エストニア"],
    EG: ["EGY", "Egypt", "Ägypten", "埃及", "埃及", "Egipto", "Égypte", "エジプト"],
    EH: ["ESH", "Western Sahara", "Westsahara", "西撒哈拉", "西撒哈拉", "Sáhara Occidental", "Sahara occidental", "西サハラ"],
    ER: ["ERI", "Eritrea", "Eritrea", "厄立特里亚", "厄利垂亞", "Eritrea", "Érythrée", "エリトリア"],
    ES: ["ESP", "Spain", "Spanien", "西班牙", "西班牙", "España", "Espagne", "スペイン"],
    ET: ["ETH", "Ethiopia", "Äthiopien", "埃塞俄比亚", "衣索比亞", "Etiopía", "Éthiopie", "エチオピア"],
    FI: ["FIN", "Finland", "Finnland", "芬兰", "芬蘭", "Finlandia", "Finlande", "フィンランド"],
    FJ: ["FJI", "Fiji", "Fidschi", "斐济", "斐濟", "Fiyi", "Fidji", "フィジー"],
    FK: ["FLK", "Falkland Islands", "Falklandinseln", "福克兰群岛", "福克蘭群島", "Islas Malvinas", "Îles Malouines", "フォークランド諸島"],
    FM: ["FSM", "Micronesia", "Mikronesien", "密克罗尼西亚", "密克羅尼西亞", "Micronesia", "Micronésie", "ミクロネシア連邦"],
    FO: ["FRO", "Faroe Islands", "Färöer", "法罗群岛", "法羅群島", "Islas Feroe", "Îles Féroé", "フェロー諸島"],
    FR: ["FRA", "France", "Frankreich", "法国", "法國", "Francia", "France", "フランス"],
    GA: ["GAB", "Gabon", "Gabun", "加蓬", "加彭", "Gabón", "Gabon", "ガボン"],
    GB: ["GBR", "United Kingdom", "Vereinigtes Königreich", "英国", "英國", "Reino Unido", "Royaume-Uni", "イギリス"],
    GD: ["GRD", "Grenada", "Grenada", "格林纳达", "格瑞那達", "Granada", "Grenade", "グレナダ"],
    GE: ["GEO", "Georgia", "Georgien", "格鲁吉亚", "喬治亞", "Georgia", "Géorgie", "ジョージア"],
    GF: ["GUF", "French Guiana", "Französisch-Guayana", "法属圭亚那", "法屬圭亞那", "Guayana Francesa", "Guyane française", "仏領ギアナ"],
    GG: ["GGY", "Guernsey", "Guernsey", "根西岛", "根息", "Guernesey", "Guernesey", "ガーンジー"],
    GH: ["GHA", "Ghana", "Ghana", "加纳", "迦納", "Ghana", "Ghana", "ガーナ"],
    GI: ["GIB", "Gibraltar", "Gibraltar", "直布罗陀", "直布羅陀", "Gibraltar", "Gibraltar", "ジブラルタル"],
    GL: ["GRL", "Greenland", "Grönland", "格陵兰", "格陵蘭", "Groenlandia", "Groenland", "グリーンランド"],
    GM: ["GMB", "Gambia", "Gambia", "冈比亚", "甘比亞", "Gambia", "Gambie", "ガンビア"],
    GN: ["GIN", "Guinea", "Guinea", "几内亚", "幾內亞", "Guinea", "Guinée", "ギニア"],
    GP: ["GLP", "Guadeloupe", "Guadeloupe", "瓜德罗普", "瓜地洛普", "Guadalupe", "Guadeloupe", "グアドループ"],
    GQ: ["GNQ", "Equatorial Guinea", "Äquatorialguinea", "赤道几内亚", "赤道幾內亞", "Guinea Ecuatorial", "Guinée équatoriale", "赤道ギニア"],
    GR: ["GRC", "Greece", "Griechenland", "希腊", "希臘", "Grecia", "Grèce", "ギリシャ"],
    GS: ["SGS", "South Georgia & South Sandwich Islands", "Südgeorgien und die Südlichen Sandwichinseln", "南乔治亚和南桑威奇群岛", "南喬治亞與南三明治群島", "Islas Georgia del Sur y Sandwich del Sur", "Géorgie du Sud-et-les Îles Sandwich du Sud", "サウスジョージア・サウスサンドウィッチ諸島"],
    GT: ["GTM", "Guatemala", "Guatemala", "危地马拉", "瓜地馬拉", "Guatemala", "Guatemala", "グアテマラ"],
    GU: ["GUM", "Guam", "Guam", "关岛", "關島", "Guam", "Guam", "グアム"],
    GW: ["GNB", "Guinea-Bissau", "Guinea-Bissau", "几内亚比绍", "幾內亞比索", "Guinea-Bisáu", "Guinée-Bissau", "ギニアビサウ"],
    GY: ["GUY", "Guyana", "Guyana", "圭亚那", "蓋亞那", "Guyana", "Guyana", "ガイアナ"],
    HK: ["HKG", "Hong Kong", "Hongkong", "香港", "香港", "RAE de Hong Kong (China)", "R.A.S. chinoise de Hong Kong", "中華人民共和国香港特別行政区"],
    HM: ["HMD", "Heard & McDonald Islands", "Heard und McDonaldinseln", "赫德岛和麦克唐纳群岛", "赫德島及麥唐納群島", "Islas Heard y McDonald", "Îles Heard-et-MacDonald", "ハード島・マクドナルド諸島"],
    HN: ["HND", "Honduras", "Honduras", "洪都拉斯", "宏都拉斯", "Honduras", "Honduras", "ホンジュラス"],
    HR: ["HRV", "Croatia", "Kroatien", "克罗地亚", "克羅埃西亞", "Croacia", "Croatie", "クロアチア"],
    HT: ["HTI", "Haiti", "Haiti", "海地", "海地", "Haití", "Haïti", "ハイチ"],
    HU: ["HUN", "Hungary", "Ungarn", "匈牙利", "匈牙利", "Hungría", "Hongrie", "ハンガリー"],
    ID: ["IDN", "Indonesia", "Indonesien", "印度尼西亚", "印尼", "Indonesia", "Indonésie", "インドネシア"],
    IE: ["IRL", "Ireland", "Irland", "爱尔兰", "愛爾蘭", "Irlanda", "Irlande", "アイルランド"],
    IL: ["ISR", "Israel", "Israel", "以色列", "以色列", "Israel", "Israël", "イスラエル"],
    IM: ["IMN", "Isle of Man", "Isle of Man", "马恩岛", "曼島", "Isla de Man", "Île de Man", "マン島"],
    IN: ["IND", "India", "Indien", "印度", "印度", "India", "Inde", "インド"],
    IO: ["IOT", "British Indian Ocean Territory", "Britisches Territorium im Indischen Ozean", "英属印度洋领地", "英屬印度洋領地", "Territorio Británico del Océano Índico", "Territoire britannique de l’océan Indien", "英領インド洋地域"],
    IQ: ["IRQ", "Iraq", "Irak", "伊拉克", "伊拉克", "Irak", "Irak", "イラク"],
    IR: ["IRN", "Iran", "Iran", "伊朗", "伊朗", "Irán", "Iran", "イラン"],
    IS: ["ISL", "Iceland", "Island", "冰岛", "冰島", "Islandia", "Islande", "アイスランド"],
    IT: ["ITA", "Italy", "Italien", "意大利", "義大利", "Italia", "Italie", "イタリア"],
    JE: ["JEY", "Jersey", "Jersey", "泽西岛", "澤西島", "Jersey", "Jersey", "ジャージー"],
    JM: ["JAM", "Jamaica", "Jamaika", "牙买加", "牙買加", "Jamaica", "Jamaïque", "ジャマイカ"],
    JO: ["JOR", "Jordan", "Jordanien", "约旦", "約旦", "Jordania", "Jordanie", "ヨルダン"],
    JP: ["JPN", "Japan", "Japan", "日本", "日本", "Japón", "Japon", "日本"],
    KE: ["KEN", "Kenya", "Kenia", "肯尼亚", "肯亞", "Kenia", "Kenya", "ケニア"],
    KG: ["KGZ", "Kyrgyzstan", "Kirgisistan", "吉尔吉斯斯坦", "吉爾吉斯", "Kirguistán", "Kirghizstan", "キルギス"],
    KH: ["KHM", "Cambodia", "Kambodscha", "柬埔寨", "柬埔寨", "Camboya", "Cambodge", "カンボジア"],
    KI: ["KIR", "Kiribati", "Kiribati", "基里巴斯", "吉里巴斯", "Kiribati", "Kiribati", "キリバス"],
    KM: ["COM", "Comoros", "Komoren", "科摩罗", "葛摩", "Comoras", "Comores", "コモロ"],
    KN: ["KNA", "St. Kitts & Nevis", "St. Kitts und Nevis", "圣基茨和尼维斯", "聖克里斯多福及尼維斯", "San Cristóbal y Nieves", "Saint-Christophe-et-Niévès", "セントクリストファー・ネーヴィス"],
    KP: ["PRK", "North Korea", "Nordkorea", "朝鲜", "北韓", "Corea del Norte", "Corée du Nord", "北朝鮮"],
    KR: ["KOR", "South Korea", "Südkorea", "韩国", "南韓", "Corea del Sur", "Corée du Sud", "韓国"],
    KW: ["KWT", "Kuwait", "Kuwait", "科威特", "科威特", "Kuwait", "Koweït", "クウェート"],
    KY: ["CYM", "Cayman Islands", "Kaimaninseln", "开曼群岛", "開曼群島", "Islas Caimán", "Îles Caïmans", "ケイマン諸島"],
    KZ: ["KAZ", "Kazakhstan", "Kasachstan", "哈萨克斯坦", "哈薩克", "Kazajistán", "Kazakhstan", "カザフスタン"],
    LA: ["LAO", "Laos", "Laos", "老挝", "寮國", "Laos", "Laos", "ラオス"],
    LB: ["LBN", "Lebanon", "Libanon", "黎巴嫩", "黎巴嫩", "Líbano", "Liban", "レバノン"],
    LC: ["LCA", "St. Lucia", "St. Lucia", "圣卢西亚", "聖露西亞", "Santa Lucía", "Sainte-Lucie", "セントルシア"],
    LI: ["LIE", "Liechtenstein", "Liechtenstein", "列支敦士登", "列支敦斯登", "Liechtenstein", "Liechtenstein", "リヒテンシュタイン"],
    LK: ["LKA", "Sri Lanka", "Sri Lanka", "斯里兰卡", "斯里蘭卡", "Sri Lanka", "Sri Lanka", "スリランカ"],
    LR: ["LBR", "Liberia", "Liberia", "利比里亚", "賴比瑞亞", "Liberia", "Liberia", "リベリア"],
    LS: ["LSO", "Lesotho", "Lesotho", "莱索托", "賴索托", "Lesoto", "Lesotho", "レソト"],
    LT: ["LTU", "Lithuania", "Litauen", "立陶宛", "立陶宛", "Lituania", "Lituanie", "リトアニア"],
    LU: ["LUX", "Luxembourg", "Luxemburg", "卢森堡", "盧森堡", "Luxemburgo", "Luxembourg", "ルクセンブルク"],
    LV: ["LVA", "Latvia", "Lettland", "拉脱维亚", "拉脫維亞", "Letonia", "Lettonie", "ラトビア"],
    LY: ["LBY", "Libya", "Libyen", "利比亚", "利比亞", "Libia", "Libye", "リビア"],
    MA: ["MAR", "Morocco", "Marokko", "摩洛哥", "摩洛哥", "Marruecos", "Maroc", "モロッコ"],
    MC: ["MCO", "Monaco", "Monaco", "摩纳哥", "摩納哥", "Mónaco", "Monaco", "モナコ"],
    MD: ["MDA", "Moldova", "Republik Moldau", "摩尔多瓦", "摩爾多瓦", "Moldavia", "Moldavie", "モルドバ"],
    ME: ["MNE", "Montenegro", "Montenegro", "黑山", "蒙特內哥羅", "Montenegro", "Monténégro", "モンテネグロ"],
    MF: ["MAF", "St. Martin", "St. Martin", "法属圣马丁", "法屬聖馬丁", "San Martín", "Saint-Martin", "サン・マルタン"],
    MG: ["MDG", "Madagascar", "Madagaskar", "马达加斯加", "馬達加斯加", "Madagascar", "Madagascar", "マダガスカル"],
    MH: ["MHL", "Marshall Islands", "Marshallinseln", "马绍尔群岛", "馬紹爾群島", "Islas Marshall", "Îles Marshall", "マーシャル諸島"],
    MK: ["MKD", "North Macedonia", "Nordmazedonien", "北马其顿", "北馬其頓", "Macedonia del Norte", "Macédoine du Nord", "北マケドニア"],
    ML: ["MLI", "Mali", "Mali", "马里", "馬利", "Mali", "Mali", "マリ"],
    MM: ["MMR", "Myanmar (Burma)", "Myanmar", "缅甸", "緬甸", "Myanmar (Birmania)", "Myanmar (Birmanie)", "ミャンマー (ビルマ)"],
    MN: ["MNG", "Mongolia", "Mongolei", "蒙古", "蒙古", "Mongolia", "Mongolie", "モンゴル"],
    MO: ["MAC", "Macao", "Macau", "澳门", "澳門", "RAE de Macao (China)", "R.A.S. chinoise de Macao", "中華人民共和国マカオ特別行政区"],
    MP: ["MNP", "Northern Mariana Islands", "Nördliche Marianen", "北马里亚纳群岛", "北馬利安納群島", "Islas Marianas del Norte", "Îles Mariannes du Nord", "北マリアナ諸島"],
    MQ: ["MTQ", "Martinique", "Martinique", "马提尼克", "馬丁尼克", "Martinica", "Martinique", "マルティニーク"],
    MR: ["MRT", "Mauritania", "Mauretanien", "毛里塔尼亚", "茅利塔尼亞", "Mauritania", "Mauritanie", "モーリタニア"],
    MS: ["MSR", "Montserrat", "Montserrat", "蒙特塞拉特", "蒙哲臘", "Montserrat", "Montserrat", "モントセラト"],
    MT: ["MLT", "Malta", "Malta", "马耳他", "馬爾他", "Malta", "Malte", "マルタ"],
    MU: ["MUS", "Mauritius", "Mauritius", "毛里求斯", "模里西斯", "Mauricio", "Maurice", "モーリシャス"],
    MV: ["MDV", "Maldives", "Malediven", "马尔代夫", "馬爾地夫", "Maldivas", "Maldives", "モルディブ"],
    MW: ["MWI", "Malawi", "Malawi", "马拉维", "馬拉威", "Malaui", "Malawi", "マラウイ"],
    MX: ["MEX", "Mexico", "Mexiko", "墨西哥", "墨西哥", "México", "Mexique", "メキシコ"],
    MY: ["MYS", "Malaysia", "Malaysia", "马来西亚", "馬來西亞", "Malasia", "Malaisie", "マレーシア"],
    MZ: ["MOZ", "Mozambique", "Mosambik", "莫桑比克", "莫三比克", "Mozambique", "Mozambique", "モザンビーク"],
    NA: ["NAM", "Namibia", "Namibia", "纳米比亚", "納米比亞", "Namibia", "Namibie", "ナミビア"],
    NC: ["NCL", "New Caledonia", "Neukaledonien", "新喀里多尼亚", "新喀里多尼亞", "Nueva Caledonia", "Nouvelle-Calédonie", "ニューカレドニア"],
    NE: ["NER", "Niger", "Niger", "尼日尔", "尼日", "Níger", "Niger", "ニジェール"],
    NF: ["NFK", "Norfolk Island", "Norfolkinsel", "诺福克岛", "諾福克島", "Isla Norfolk", "Île Norfolk", "ノーフォーク島"],
    NG: ["NGA", "Nigeria", "Nigeria", "尼日利亚", "奈及利亞", "Nigeria", "Nigeria", "ナイジェリア"],
    NI: ["NIC", "Nicaragua", "Nicaragua", "尼加拉瓜", "尼加拉瓜", "Nicaragua", "Nicaragua", "ニカラグア"],
    NL: ["NLD", "Netherlands", "Niederlande", "荷兰", "荷蘭", "Países Bajos", "Pays-Bas", "オランダ"],
    NO: ["NOR", "Norway", "Norwegen", "挪威", "挪威", "Noruega", "Norvège", "ノルウェー"],
    NP: ["NPL", "Nepal", "Nepal", "尼泊尔", "尼泊爾", "Nepal", "Népal", "ネパール"],
    NR: ["NRU", "Nauru", "Nauru", "瑙鲁", "諾魯", "Nauru", "Nauru", "ナウル"],
    NU: ["NIU", "Niue", "Niue", "纽埃", "紐埃島", "Niue", "Niue", "ニウエ"],
    NZ: ["NZL", "New Zealand", "Neuseeland", "新西兰", "紐西蘭", "Nueva Zelanda", "Nouvelle-Zélande", "ニュージーランド"],
    OM: ["OMN", "Oman", "Oman", "阿曼", "阿曼", "Omán", "Oman", "オマーン"],
    PA: ["PAN", "Panama", "Panama", "巴拿马", "巴拿馬", "Panamá", "Panama", "パナマ"],
    PE: ["PER", "Peru", "Peru", "秘鲁", "秘魯", "Perú", "Pérou", "ペルー"],
    PF: ["PYF", "French Polynesia", "Französisch-Polynesien", "法属波利尼西亚", "法屬玻里尼西亞", "Polinesia Francesa", "Polynésie française", "仏領ポリネシア"],
    PG: ["PNG", "Papua New Guinea", "Papua-Neuguinea", "巴布亚新几内亚", "巴布亞紐幾內亞", "Papúa Nueva Guinea", "Papouasie-Nouvelle-Guinée", "パプアニューギニア"],
    PH: ["PHL", "Philippines", "Philippinen", "菲律宾", "菲律賓", "Filipinas", "Philippines", "フィリピン"],
    PK: ["PAK", "Pakistan", "Pakistan", "巴基斯坦", "巴基斯坦", "Pakistán", "Pakistan", "パキスタン"],
    PL: ["POL", "Poland", "Polen", "波兰", "波蘭", "Polonia", "Pologne", "ポーランド"],
    PM: ["SPM", "St. Pierre & Miquelon", "St. Pierre und Miquelon", "圣皮埃尔和密克隆群岛", "聖皮埃與密克隆群島", "San Pedro y Miquelón", "Saint-Pierre-et-Miquelon", "サンピエール島・ミクロン島"],
    PN: ["PCN", "Pitcairn Islands", "Pitcairninseln", "皮特凯恩群岛", "皮特肯群島", "Islas Pitcairn", "Îles Pitcairn", "ピトケアン諸島"],
    PR: ["PRI", "Puerto Rico", "Puerto Rico", "波多黎各", "波多黎各", "Puerto Rico", "Porto Rico", "プエルトリコ"],
    PS: ["PSE", "Palestinian Territories", "Palästinensische Autonomiegebiete", "巴勒斯坦领土", "巴勒斯坦自治區", "Territorios Palestinos", "Territoires palestiniens", "パレスチナ自治区"],
    PT: ["PRT", "Portugal", "Portugal", "葡萄牙", "葡萄牙", "Portugal", "Portugal", "ポルトガル"],
    PW: ["PLW", "Palau", "Palau", "帕劳", "帛琉", "Palaos", "Palaos", "パラオ"],
    PY: ["PRY", "Paraguay", "Paraguay", "巴拉圭", "巴拉圭", "Paraguay", "Paraguay", "パラグアイ"],
    QA: ["QAT", "Qatar", "Katar", "卡塔尔", "卡達", "Catar", "Qatar", "カタール"],
    RE: ["REU", "Réunion", "Réunion", "留尼汪", "留尼旺", "Reunión", "La Réunion", "レユニオン"],
    RO: ["ROU", "Romania", "Rumänien", "罗马尼亚", "羅馬尼亞", "Rumanía", "Roumanie", "ルーマニア"],
    RS: ["SRB", "Serbia", "Serbien", "塞尔维亚", "塞爾維亞", "Serbia", "Serbie", "セルビア"],
    RU: ["RUS", "Russia", "Russland", "俄罗斯", "俄羅斯", "Rusia", "Russie", "ロシア"],
    RW: ["RWA", "Rwanda", "Ruanda", "卢旺达", "盧安達", "Ruanda", "Rwanda", "ルワンダ"],
    SA: ["SAU", "Saudi Arabia", "Saudi-Arabien", "沙特阿拉伯", "沙烏地阿拉伯", "Arabia Saudí", "Arabie saoudite", "サウジアラビア"],
    SB: ["SLB", "Solomon Islands", "Salomonen", "所罗门群岛", "索羅門群島", "Islas Salomón", "Îles Salomon", "ソロモン諸島"],
    SC: ["SYC", "Seychelles", "Seychellen", "塞舌尔", "塞席爾", "Seychelles", "Seychelles", "セーシェル"],
    SD: ["SDN", "Sudan", "Sudan", "苏丹", "蘇丹", "Sudán", "Soudan", "スーダン"],
    SE: ["SWE", "Sweden", "Schweden", "瑞典", "瑞典", "Suecia", "Suède", "スウェーデン"],
    SG: ["SGP", "Singapore", "Singapur", "新加坡", "新加坡", "Singapur", "Singapour", "シンガポール"],
    SH: ["SHN", "St. Helena", "St. Helena", "圣赫勒拿", "聖赫勒拿島", "Santa Elena", "Sainte-Hélène", "セントヘレナ"],
    SI: ["SVN", "Slovenia", "Slowenien", "斯洛文尼亚", "斯洛維尼亞", "Eslovenia", "Slovénie", "スロベニア"],
    SJ: ["SJM", "Svalbard & Jan Mayen", "Spitzbergen und Jan Mayen", "斯瓦尔巴和扬马延", "挪威屬斯瓦巴及尖棉", "Svalbard y Jan Mayen", "Svalbard et Jan Mayen", "スバールバル諸島・ヤンマイエン島"],
    SK: ["SVK", "Slovakia", "Slowakei", "斯洛伐克", "斯洛伐克", "Eslovaquia", "Slovaquie", "スロバキア"],
    SL: ["SLE", "Sierra Leone", "Sierra Leone", "塞拉利昂", "獅子山", "Sierra Leona", "Sierra Leone", "シエラレオネ"],
    SM: ["SMR", "San Marino", "San Marino", "圣马力诺", "聖馬利諾", "San Marino", "Saint-Marin", "サンマリノ"],
    SN: ["SEN", "Senegal", "Senegal", "塞内加尔", "塞內加爾", "Senegal", "Sénégal", "セネガル"],
    SO: ["SOM", "Somalia", "Somalia", "索马里", "索馬利亞", "Somalia", "Somalie", "ソマリア"],
    SR: ["SUR", "Suriname", "Suriname", "苏里南", "蘇利南", "Surinam", "Suriname", "スリナム"],
    SS: ["SSD", "South Sudan", "Südsudan", "南苏丹", "南蘇丹", "Sudán del Sur", "Soudan du Sud", "南スーダン"],
    ST: ["STP", "São Tomé & Príncipe", "São Tomé und Príncipe", "圣多美和普林西比", "聖多美普林西比", "Santo Tomé y Príncipe", "Sao Tomé-et-Principe", "サントメ・プリンシペ"],
    SV: ["SLV", "El Salvador", "El Salvador", "萨尔瓦多", "薩爾瓦多", "El Salvador", "Salvador", "エルサルバドル"],
    SX: ["SXM", "Sint Maarten", "Sint Maarten", "荷属圣马丁", "荷屬聖馬丁", "Sint Maarten", "Saint-Martin (partie néerlandaise)", "シント・マールテン"],
    SY: ["SYR", "Syria", "Syrien", "叙利亚", "敘利亞", "Siria", "Syrie", "シリア"],
    SZ: ["SWZ", "Eswatini", "Eswatini", "斯威士兰", "史瓦帝尼", "Esuatini", "Eswatini", "エスワティニ"],
    TC: ["TCA", "Turks & Caicos Islands", "Turks- und Caicosinseln", "特克斯和凯科斯群岛", "土克斯及開科斯群島", "Islas Turcas y Caicos", "Îles Turques-et-Caïques", "タークス・カイコス諸島"],
    TD: ["TCD", "Chad", "Tschad", "乍得", "查德", "Chad", "Tchad", "チャド"],
    TF: ["ATF", "French Southern Territories", "Französische Süd- und Antarktisgebiete", "法属南部领地", "法屬南部屬地", "Territorios Australes Franceses", "Terres australes françaises", "仏領極南諸島"],
    TG: ["TGO", "Togo", "Togo", "多哥", "多哥", "Togo", "Togo", "トーゴ"],
    TH: ["THA", "Thailand", "Thailand", "泰国", "泰國", "Tailandia", "Thaïlande", "タイ"],
    TJ: ["TJK", "Tajikistan", "Tadschikistan", "塔吉克斯坦", "塔吉克", "Tayikistán", "Tadjikistan", "タジキスタン"],
    TK: ["TKL", "Tokelau", "Tokelau", "托克劳", "托克勞群島", "Tokelau", "Tokelau", "トケラウ"],
    TL: ["TLS", "Timor-Leste", "Timor-Leste", "东帝汶", "東帝汶", "Timor-Leste", "Timor oriental", "東ティモール"],
    TM: ["TKM", "Turkmenistan", "Turkmenistan", "土库曼斯坦", "土庫曼", "Turkmenistán", "Turkménistan", "トルクメニスタン"],
    TN: ["TUN", "Tunisia", "Tunesien", "突尼斯", "突尼西亞", "Túnez", "Tunisie", "チュニジア"],
    TO: ["TON", "Tonga", "Tonga", "汤加", "東加", "Tonga", "Tonga", "トンガ"],
    TR: ["TUR", "Türkiye", "Türkei", "土耳其", "土耳其", "Turquía", "Turquie", "トルコ"],
    TT: ["TTO", "Trinidad & Tobago", "Trinidad und Tobago", "特立尼达和多巴哥", "千里達及托巴哥", "Trinidad y Tobago", "Trinité-et-Tobago", "トリニダード・トバゴ"],
    TV: ["TUV", "Tuvalu", "Tuvalu", "图瓦卢", "吐瓦魯", "Tuvalu", "Tuvalu", "ツバル"],
    TW: ["TWN", "Taiwan", "Taiwan", "台湾", "台灣", "Taiwán", "Taïwan", "台湾"],
    TZ: ["TZA", "Tanzania", "Tansania", "坦桑尼亚", "坦尚尼亞", "Tanzania", "Tanzanie", "タンザニア"],
    UA: ["UKR", "Ukraine", "Ukraine", "乌克兰", "烏克蘭", "Ucrania", "Ukraine", "ウクライナ"],
    UG: ["UGA", "Uganda", "Uganda", "乌干达", "烏干達", "Uganda", "Ouganda", "ウガンダ"],
    UM: ["UMI", "U.S. Outlying Islands", "Amerikanische Überseeinseln", "美国本土外小岛屿", "美國本土外小島嶼", "Islas menores alejadas de EE. UU.", "Îles mineures éloignées des États-Unis", "合衆国領有小離島"],
    US: ["USA", "United States", "Vereinigte Staaten", "美国", "美國", "Estados Unidos", "États-Unis", "アメリカ合衆国"],
    UY: ["URY", "Uruguay", "Uruguay", "乌拉圭", "烏拉圭", "Uruguay", "Uruguay", "ウルグアイ"],
    UZ: ["UZB", "Uzbekistan", "Usbekistan", "乌兹别克斯坦", "烏茲別克", "Uzbekistán", "Ouzbékistan", "ウズベキスタン"],
    VA: ["VAT", "Vatican City", "Vatikanstadt", "梵蒂冈", "梵蒂岡", "Ciudad del Vaticano", "État de la Cité du Vatican", "バチカン市国"],
    VC: ["VCT", "St. Vincent & Grenadines", "St. Vincent und die Grenadinen", "圣文森特和格林纳丁斯", "聖文森及格瑞那丁", "San Vicente y las Granadinas", "Saint-Vincent-et-les Grenadines", "セントビンセント及びグレナディーン諸島"],
    VE: ["VEN", "Venezuela", "Venezuela", "委内瑞拉", "委內瑞拉", "Venezuela", "Venezuela", "ベネズエラ"],
    VG: ["VGB", "British Virgin Islands", "Britische Jungferninseln", "英属维尔京群岛", "英屬維京群島", "Islas Vírgenes Británicas", "Îles Vierges britanniques", "英領ヴァージン諸島"],
    VI: ["VIR", "U.S. Virgin Islands", "Amerikanische Jungferninseln", "美属维尔京群岛", "美屬維京群島", "Islas Vírgenes de EE. UU.", "Îles Vierges des États-Unis", "米領ヴァージン諸島"],
    VN: ["VNM", "Vietnam", "Vietnam", "越南", "越南", "Vietnam", "Viêt Nam", "ベトナム"],
    VU: ["VUT", "Vanuatu", "Vanuatu", "瓦努阿图", "萬那杜", "Vanuatu", "Vanuatu", "バヌアツ"],
    WF: ["WLF", "Wallis & Futuna", "Wallis und Futuna", "瓦利斯和富图纳", "瓦利斯群島和富圖那群島", "Wallis y Futuna", "Wallis-et-Futuna", "ウォリス・フツナ"],
    WS: ["WSM", "Samoa", "Samoa", "萨摩亚", "薩摩亞", "Samoa", "Samoa", "サモア"],
    YE: ["YEM", "Yemen", "Jemen", "也门", "葉門", "Yemen", "Yémen", "イエメン"],
    YT: ["MYT", "Mayotte", "Mayotte", "马约特", "馬約特島", "Mayotte", "Mayotte", "マヨット"],
    ZA: ["ZAF", "South Africa", "Südafrika", "南非", "南非", "Sudáfrica", "Afrique du Sud", "南アフリカ"],
    ZM: ["ZMB", "Zambia", "Sambia", "赞比亚", "尚比亞", "Zambia", "Zambie", "ザンビア"],
    ZW: ["ZWE", "Zimbabwe", "Simbabwe", "津巴布韦", "辛巴威", "Zimbabue", "Zimbabwe", "ジンバブエ"]
};

var alpha2 = {};
Object.keys(countries).forEach(function (code) { alpha2[countries[code][0]] = code; });
var columns = {'en': 1, 'de': 2, 'zh-Hans': 3, 'zh-Hant': 4, 'es': 5, 'fr': 6, 'ja': 7};
// CLDR display names sorted with base-letter collation (pinyin in Chinese).
// Precomputed because Qt 5's localeCompare ignores the requested locale.
var alphabetical = {
    'es': ('AF AL DE AD AO AI AQ AG SA DZ AR AM AW AU AT AZ BS BD BB BH BE BZ BJ BM BY BO BA BW BR BN BG BF ' +
        'BI BT CV KH CM CA BQ QA TD CZ CL CN CY VA CO KM CG KP KR CR CI HR CU CW DK DM EC EG SV AE ER SK ' +
        'SI ES US EE SZ ET PH FI FJ FR GA GM GE GH GI GD GR GL GP GU GT GF GG GN GQ GW GY HT HN HU IN ID ' +
        'IQ IR IE BV IM CX NF IS AX KY CC CK FO GS HM FK MP MH UM PN SB TC VG VI IL IT JM JP JE JO KZ KE ' +
        'KG KI KW LA LS LV LB LR LY LI LT LU MK MG MY MW MV ML MT MA MQ MU MR YT MX FM MD MC MN ME MS MZ ' +
        'MM NA NR NP NI NE NG NU NO NC NZ OM NL PK PW PA PG PY PE PF PL PT PR HK MO GB CF CD DO RE RW RO ' +
        'RU EH WS AS BL KN SM MF PM VC SH LC ST SN RS SC SL SG SX SY SO LK ZA SD SS SE CH SR SJ TH TW TZ ' +
        'TJ IO TF PS TL TG TK TO TT TN TM TR TV UA UG UY UZ VU VE VN WF YE DJ ZM ZW').split(' '),
    'fr': ('AF ZA AL DZ DE AD AO AI AQ AG SA AR AM AW AU AT AZ BS BH BD BB BE BZ BJ BM BT BY BO BA BW BR BN ' +
        'BG BF BI KH CM CA CV CL CN CY CO KM CG CD KP KR CR CI HR CU CW DK DJ DM EG AE EC ER ES EE SZ VA ' +
        'US ET FJ FI FR GA GM GE GS GH GI GR GD GL GP GU GT GG GN GQ GW GY GF HT HN HU BV CX IM NF AX KY ' +
        'CC CK FO HM FK MP MH UM PN SB TC VG VI IN ID IQ IR IE IS IL IT JM JP JE JO KZ KE KG KI KW RE LA ' +
        'LS LV LB LR LY LI LT LU MK MG MY MW MV ML MT MA MQ MU MR YT MX FM MD MC MN ME MS MZ MM NA NR NP ' +
        'NI NE NG NU NO NC NZ OM UG UZ PK PW PA PG PY NL BQ PE PH PL PF PR PT QA HK MO CF DO RO GB RU RW ' +
        'EH BL KN SM MF SX PM VC SH LC SV WS AS ST SN RS SC SL SG SK SI SO SD SS LK SE CH SR SJ SY TJ TW ' +
        'TZ TD CZ TF IO PS TH TL TG TK TO TT TN TM TR TV UA UY VU VE VN WF YE ZM ZW').split(' '),
    'ja': ('IS IE AZ AF US AE DZ AR AW AL AM AI AO AG AD YE GB IL IT IQ IR IN ID WF UG UA UZ UY EC EG EE SZ ' +
        'ET ER SV AU AT AX OM NL BQ GH CV GG GY KZ QA CA GA CM GM KH GN GW CY CU CW GR KI KG GT GP GU KW ' +
        'CK GL CX GD HR KY KE CI CC CR KM CO CG CD SA GS WS BL MF ST ZM PM SM SL DJ GI JE JM GE SY SG SX ' +
        'ZW CH SE SD SJ ES SR LK SK SI SC SN RS KN VC SH LC SO SB TC TH TJ TZ CZ TD TN CL TV DK DE TG TK ' +
        'DO DM TT TM TR TO NG NR NA NU NI NE NC NZ NP NF NO HM BH HT PK VA PA VU BS PG BM PW PY BB PS HU ' +
        'BD PN FJ PH FI BT BV PR FO FK BR FR BG BF BN BI VN BJ VE BY BZ PE BE PL BA BW BO PT HN MH MG YT ' +
        'MW ML MT MQ MY IM FM MM MX MU MR MZ MC MV MD MA MN ME MS JO LA LV LT LY LI LR RO LU RW LS LB RE ' +
        'RU IO VG KR UM EH GQ TW CF MO HK CN TL ZA SS AQ JP GF PF TF VI AS MK MP KP').split(' '),
    'en': ('AF AX AL DZ AS AD AO AI AQ AG AR AM AW AU AT AZ BS BH BD BB BY BE BZ BJ BM BT BO BA BW BV BR IO ' +
        'VG BN BG BF BI KH CM CA CV BQ KY CF TD CL CN CX CC CO KM CG CD CK CR CI HR CU CW CY CZ DK DJ DM ' +
        'DO EC EG SV GQ ER EE SZ ET FK FO FJ FI FR GF PF TF GA GM GE DE GH GI GR GL GD GP GU GT GG GN GW ' +
        'GY HT HM HN HK HU IS IN ID IR IQ IE IM IL IT JM JP JE JO KZ KE KI KW KG LA LV LB LS LR LY LI LT ' +
        'LU MO MG MW MY MV ML MT MH MQ MR MU YT MX FM MD MC MN ME MS MA MZ MM NA NR NP NL NC NZ NI NE NG ' +
        'NU NF KP MK MP NO OM PK PW PS PA PG PY PE PH PN PL PT PR QA RE RO RU RW WS SM ST SA SN RS SC SL ' +
        'SG SX SK SI SB SO ZA GS KR SS ES LK BL SH KN LC MF PM VC SD SR SJ SE CH SY TW TJ TZ TH TL TG TK ' +
        'TO TT TN TR TM TC TV UM VI UG UA AE GB US UY UZ VU VA VE VN WF EH YE ZM ZW').split(' '),
    'de': ('AF EG AX AL DZ AS VI UM AD AO AI AQ AG GQ AR AM AW AZ ET AU BS BH BD BB BY BE BZ BJ BM BT BO BA ' +
        'BW BV BR VG IO BN BG BF BI CV CL CN CK CR CI CW DK DE DM DO DJ EC SV ER EE SZ FK FO FJ FI FR GF ' +
        'PF TF GA GM GE GH GI GD GR GL GP GU GT GG GN GW GY HT HM HN HK IN ID IQ IR IE IS IM IL IT JM JP ' +
        'YE JE JO KY KH CM CA BQ KZ QA KE KG KI CC CO KM CG CD HR CU KW LA LS LV LB LR LY LI LT LU MO MG ' +
        'MW MY MV ML MT MA MH MQ MR MU YT MX FM MC MN ME MS MZ MM NA NR NP NC NZ NI NL NE NG NU KP MP MK ' +
        'NF NO OM AT PK PS PW PA PG PY PE PH PN PL PT PR MD RE RW RO RU SB ZM WS SM ST SA SE CH SN RS SC ' +
        'SL ZW SG SX SK SI SO ES SJ LK BL SH KN LC MF PM VC ZA SD GS KR SS SR SY TJ TW TZ TH TL TG TK TO ' +
        'TT TD CZ TN TR TM TC TV UG UA HU UY UZ VU VA VE AE US GB VN WF CX EH CF CY').split(' '),
    'zh-Hans': ('AL DZ AF AR AE AW OM AZ EG ET IE EE AD AO AI AG AT AX AU MO BB PG BS PK PY PS BH PA BR BY BM BG ' +
        'MP MK BJ BE IS PR PL BA BO BZ BW BT BF BI BV KP GQ DK DE TL TG DO DM RU EC ER FR FO PF GF TF MF ' +
        'VA PH FJ FI CV FK GM CG CD CO CR GD GL GE GG CU GP GU GY KZ HT KR NL BQ SX HM ME HN KI DJ KG GN ' +
        'GW CA GH GA KH CZ ZW CM QA KY CC KM CI KW HR KE CK CW LV LS LA LB LT LR LY LI RE LU RW RO MG IM ' +
        'MV MT MW MY ML MH MQ YT MU MR US UM AS VI MN MS BD PE FM MM MD MA MC MZ MX NA ZA AQ GS SS NR NI ' +
        'NP NE NG NU NO NF PW PN PT JP SE CH SV WS RS SL SN CY SC SA BL CX ST SH KN LC SM PM VC LK SK SI ' +
        'SJ SZ SD SR SB SO TJ TW TH TZ TO TC TT TN TV TR TM TK WF VU GT VE BN UG UA UY UZ ES EH GR HK SG ' +
        'NC NZ HU SY JM AM YE IQ IR IL IT IN ID GB VG IO JO VN ZM JE TD GI CL CF CN').split(' '),
    'zh-Hant': ('AL DZ AF AR AE OM EG IE EE AD AG AO AI AT AX MO AU BB PG BS PK PY PS BH PA BR BY BM BG KP MP MK ' +
        'BZ BJ BE IS PR PL BA BW BO PW BT BF BV TD GQ DK DE TL TO TG DM DO RU EC ER FR FO PF GF TF MF VA ' +
        'PH FJ FI FK GY GM CG CD CO CR GL GD KM GG CU GP GT GU KZ HT NL BQ AW SX HM HN DJ KG KI GN GW CA ' +
        'GA GH KH CZ CM QA KY CC KW HR KE CK CW LV LR LS LB LT LY LA LI RE RW LU RO MG MQ MV MT MW MY ML ' +
        'MH YT IM MR US UM AS VI MN ME MS BD PE FM MM MU MD MA MC MZ MX NA NG ZA KR AQ GS SS NI NP NE NU ' +
        'NZ NO SJ NF NR PN PT BI TT GE JP SE CH SV WS RS SN SC CY SA ZM BL CX ST SH KN LC SM PM VC SL SZ ' +
        'LK SK SI SD SR SB SO TJ TW TH TZ TN TR TC TM TV TK WF VU CV VE BN UG UA UY UZ ES EH GR HK CI ZW ' +
        'SG NC HU SY JM AM AZ YE IQ IR ET IL IT IN ID GB VG IO JO VN JE GI CL CF CN').split(' ')
};

function code(value) {
    var tag = String(value || '').trim().toUpperCase();
    return countries[tag] ? tag : alpha2[tag] || '';
}

function name(code, language) {
    return countries[code][columns[language] || 1];
}

function choices(current, language) {
    var order = alphabetical[language] || alphabetical.en;
    return ['auto', current].concat(order.filter(function (code) { return code !== current; }));
}

// Setup shortcuts follow the same localized order as the full picker.
var suggested = {
    en: ['AU','CA','IN','GB','US'], de: ['AT','DE','LI','CH'],
    es: ['AR','CL','CO','MX','ES'], fr: ['BE','CA','FR','LU','CH'],
    ja: ['JP'], 'zh-Hans': ['CN','MY','SG'], 'zh-Hant': ['HK','MO','TW']
};
function setupChoices(device, language) {
    var first = code(device), picks = suggested[language] || suggested.en;
    var top = first ? [first] : [], rest = [];
    (alphabetical[language] || alphabetical.en).forEach(function (id) {
        if (id !== first) (picks.indexOf(id) >= 0 ? top : rest).push(id);
    });
    return { entries: top.concat(rest), divider: top.length };
}

// Unicode CLDR 49 supplemental/timeData, territory _preferred=h. World (001) uses H.
var twelveHour = ('AE AG AL AS AU BB BD BH BM BN BO BS BT CA CO CR CU CY DJ DM DO DZ EC EG EH ER ET ' +
    'FJ FM GD GH GM GR GT GU GY HK HN IN IQ JM JO KH KI KN KP KR KW KY LB LC LR LS LY MH MO MP MR ' +
    'MW MX MY NA NI NZ OM PA PE PG PH PK PR PS PW QA SA SB SD SG SL SO SS SV SY SZ TC TD TN TO TT ' +
    'TW UM US VC VE VG VI VU WS YE').split(' ');
function usesTwelveHour(region) { return twelveHour.indexOf(region) >= 0; }
