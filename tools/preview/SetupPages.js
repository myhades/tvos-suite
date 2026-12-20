.pragma library

// Each locale uses [title, body, first action, second action]. Actions are
// positional so the same flow works across languages, including on Back.
var copy = {
    "zh-Hans": {
        setup:["设置 tvOS Suite","你可以从备份恢复主屏幕布局、偏好设置和 Home Assistant 配对，或将此设备设置为新设备。","从备份恢复","设置为新设备"],
        backup:["选取备份","选取要恢复到这台电视的备份。","客厅 · 示例备份","取消"],
        home:["主屏幕","将 tvOS Suite 设为默认主屏幕。按下遥控器上的主页按钮即可打开 tvOS Suite。","使用 tvOS Suite","保留系统主屏幕"],
        remote:["使用遥控器","按下主页按钮可返回主屏幕，按两下可打开 App 切换器。按住主页按钮可打开控制中心。","启用主页按钮控制","以后设置"],
        privacy:["减少追踪","限制电视上的广告、观看活动追踪和诊断数据上传。\n\n关闭此选项后，已应用的隐私设置将会保留。","启用减少追踪","以后设置"],
        family:["连接 Home Assistant","在电视上查看摄像头、控制家庭配件，以及接收来自家中的通知。","设置 Home Assistant","以后设置"],
        pair:["配对 Home Assistant","在 Home Assistant 中添加 tvOS Suite Companion 集成，然后输入下方的设备地址。","以后设置"],
        code:["输入代码","在 Home Assistant 中输入下方代码以完成配对。","取消"],
        paired:["已配对","现在可以在控制中心访问你的家庭配件。","继续"],
        updates:["自动更新","tvOS Suite 可以在有可用更新时自动下载，并在电视待机时安装。","自动更新","手动更新"],
        done:["准备就绪","现在可以开始使用 tvOS Suite 了。","开始使用"],
        gestures:["单按","按两下","按住"], scenes:["前门","晚安","有人按门铃"]
    },
    "zh-Hant": {
        setup:["設定 tvOS Suite","你可以從備份回復主畫面佈局、偏好設定和 Home Assistant 配對，或設定為新裝置。","從備份回復","設定為新裝置"],
        backup:["選擇備份","選擇要回復到這部電視的備份。","客廳 · 範例備份","取消"],
        home:["主畫面","將 tvOS Suite 設為預設主畫面。按下遙控器上的主畫面按鈕即可打開 tvOS Suite。","使用 tvOS Suite","保留系統主畫面"],
        remote:["使用遙控器","按一下主畫面按鈕來返回主畫面，按兩下來打開 App 切換器。按住主畫面按鈕來打開控制中心。","啟用主畫面按鈕控制","稍後設定"],
        privacy:["減少追蹤","限制電視上的廣告、觀看活動追蹤和診斷資料上傳。\n\n關閉此選項後，將保留已套用的隱私權設定。","啟用減少追蹤","稍後設定"],
        family:["連接 Home Assistant","在電視上檢視攝影機、控制家庭配件和接收家中的通知。","設定 Home Assistant","稍後設定"],
        pair:["配對 Home Assistant","在 Home Assistant 中加入 tvOS Suite Companion 整合，然後輸入下方的裝置位址。","稍後設定"],
        code:["輸入代碼","在 Home Assistant 中輸入下方代碼來完成配對。","取消"],
        paired:["已配對","現在可以在控制中心取用家庭配件。","繼續"],
        updates:["自動更新","tvOS Suite 可以自動下載可用的更新，並在電視待機時安裝。","自動更新","手動更新"],
        done:["準備就緒","現在可以開始使用 tvOS Suite 了。","開始使用"],
        gestures:["按一下","按兩下","按住"], scenes:["前門","晚安","有人按門鈴"]
    },
    en: {
        setup:["Set Up tvOS Suite","Restore your Home Screen layout, preferences, and Home Assistant pairing from a backup, or set up as new.","Restore from Backup","Set Up as New"],
        backup:["Choose a Backup","Choose a backup to restore on this TV.","Living Room · Sample Backup","Cancel"],
        home:["Home Screen","Make tvOS Suite your default Home Screen. Press the Home button on your remote to open tvOS Suite.","Use tvOS Suite","Keep System Home Screen"],
        remote:["Use Your Remote","Press the Home button to go Home. Press twice to open the App Switcher, or press and hold for Control Center.","Enable Home Button Control","Set Up Later"],
        privacy:["Reduce Tracking","Limit ads, viewing activity tracking, and diagnostic uploads on your TV.\n\nTurning this off keeps the privacy settings already applied.","Turn On Reduce Tracking","Set Up Later"],
        family:["Connect to Home Assistant","View cameras, control accessories, and receive notifications from your home on this TV.","Set Up Home Assistant","Set Up Later"],
        pair:["Pair Home Assistant","Add the tvOS Suite Companion integration in Home Assistant, then enter the device address below.","Set Up Later"],
        code:["Enter Code","Enter this code in Home Assistant to finish pairing.","Cancel"],
        paired:["Paired","You can now access your home accessories in Control Center.","Continue"],
        updates:["Automatic Updates","tvOS Suite can automatically download updates when they’re available and install them while your TV is in standby.","Update Automatically","Update Manually"],
        done:["You’re All Set","You can start using tvOS Suite now.","Get Started"],
        gestures:["Press","Press Twice","Press and Hold"], scenes:["Front Door","Good Night","Someone is at the door"]
    },
    de: {
        setup:["tvOS Suite einrichten","Stelle den Home-Bildschirm, die Einstellungen und die Home Assistant-Kopplung aus einem Backup wieder her oder richte das Gerät neu ein.","Aus Backup wiederherstellen","Als neues Gerät einrichten"],
        backup:["Backup auswählen","Wähle ein Backup für diesen Fernseher aus.","Wohnzimmer · Beispielbackup","Abbrechen"],
        home:["Home-Bildschirm","Lege tvOS Suite als Home-Bildschirm fest. Drücke die Home-Taste auf der Fernbedienung, um tvOS Suite zu öffnen.","tvOS Suite verwenden","System-Home-Bildschirm behalten"],
        remote:["Fernbedienung verwenden","Drücke die Home-Taste für den Home-Bildschirm, zweimal für den App-Umschalter. Halte sie für das Kontrollzentrum gedrückt.","Home-Taste aktivieren","Später einrichten"],
        privacy:["Tracking reduzieren","Begrenze Werbung, das Tracking deiner Sehgewohnheiten und das Senden von Diagnosedaten.\n\nBeim Ausschalten bleiben die angewendeten Datenschutzeinstellungen erhalten.","Tracking reduzieren","Später einrichten"],
        family:["Home Assistant verbinden","Sieh dir Kameras an, steuere Geräte und erhalte Mitteilungen von zu Hause auf dem Fernseher.","Home Assistant einrichten","Später einrichten"],
        pair:["Home Assistant koppeln","Füge in Home Assistant die Integration „tvOS Suite Companion“ hinzu und gib die folgende Geräteadresse ein.","Später einrichten"],
        code:["Code eingeben","Gib diesen Code in Home Assistant ein, um die Kopplung abzuschließen.","Abbrechen"],
        paired:["Gekoppelt","Du kannst jetzt im Kontrollzentrum auf deine Geräte zugreifen.","Weiter"],
        updates:["Automatische Updates","tvOS Suite kann verfügbare Updates automatisch laden und installieren, wenn der Fernseher im Standby ist.","Automatisch aktualisieren","Manuell aktualisieren"],
        done:["Alles bereit","Du kannst tvOS Suite jetzt verwenden.","Los geht’s"],
        gestures:["Drücken","Zweimal drücken","Gedrückt halten"], scenes:["Haustür","Gute Nacht","Es hat geklingelt"]
    }
}

var symbols = {setup:"cloud.fill", backup:"cloud.fill", home:"square.grid.2x2.fill",
               privacy:"lock.shield.fill", pair:"house.fill", code:"lock.fill",
               paired:"checkmark.circle.fill", updates:"gear", done:"checkmark.circle.fill"}
