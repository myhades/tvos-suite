.pragma library

// [title, body, actions ...]. The backup list comes from the device.
var copy = {
    es: {
        chooser:["No compatible con “Home Chooser”", "Puedes seguir usando la pantalla de inicio de tvOS Suite. Para usar las funciones rápidas del mando, el centro de control y el selector de apps, elimina Home Chooser.", "Continuar de todos modos"],
        setup:["Inicio rápido","Configura tvOS Suite o restaura una copia de seguridad.","Configurar manualmente","Restaurar copia de seguridad"],
        profileName:["Perfil por omisión","Elige un nombre para el perfil por omisión. Puedes añadir más perfiles en Ajustes.","Crear perfil por omisión"],
        backup:["Restaurar copia de seguridad","Coloca la copia de seguridad en la siguiente carpeta. La lista se actualiza automáticamente."],
        password:"Introduce la contraseña de la copia", incorrect:"Comprueba la contraseña e inténtalo de nuevo.",
        finishError:["No se ha podido completar la configuración","Inténtalo de nuevo en unos instantes."],
        importing:"Importando ajustes…", failed:"No se ha podido restaurar la copia", retry:"Comprueba la copia de seguridad e inténtalo de nuevo.",
        home:["Pantalla de inicio","Usa tvOS Suite como pantalla de inicio por omisión. Pulsa el botón de inicio del mando para abrir tvOS Suite.","Usar tvOS Suite","Ahora no"],
        privacy:["Tus datos y la privacidad","“Reducir el seguimiento” limita los datos de visualización que recopila el televisor y los informes de diagnóstico que envía. También ayuda a reducir el seguimiento con fines publicitarios.","Reducir el seguimiento","Ahora no"],
        analytics:["Análisis","Envía análisis limitados para ayudar a mejorar el rendimiento y la estabilidad de tvOS Suite. Si se produce un problema, se incluyen la función afectada, el tipo de error y su frecuencia. También pueden incluirse datos sobre retrasos y fotogramas perdidos.\n\nLos análisis limitados no incluyen los nombres de las apps, lo que ves, el contenido de las notificaciones ni la hora exacta de cada problema.","Enviar análisis limitado","No enviar"],
        family:["Controles de Casa","Conecta Home Assistant mediante la integración de tvOS Suite. Podrás ver las cámaras, controlar accesorios, activar escenas y recibir notificaciones.","Configurar Home Assistant","Ahora no"],
        pair:["Enlazar Home Assistant","Añade la integración de tvOS Suite en Home Assistant e introduce la dirección que aparece a continuación.","Cancelar enlace"],
        code:["Introduce el código","Introduce este código en Home Assistant.","Cancelar enlace"],
        catalog:["Continúa en Home Assistant","Elige en Home Assistant los accesorios que quieras usar. La configuración continuará automáticamente.","Cancelar enlace"],
        cancel:["¿Cancelar el enlace?","Puedes enlazar el televisor con Home Assistant más tarde en Ajustes.","Atrás"],
        pairError:["No se ha podido configurar Home Assistant", "Comprueba la conexión de red y vuelve a intentarlo."],
        offline:"No se ha podido enlazar con Home Assistant. Inténtalo más tarde.",
        paired:["Home Assistant enlazado","Ya puedes acceder a los accesorios de Casa desde el centro de control.","Continuar"],
        updates:["Actualizaciones automáticas","tvOS Suite puede descargar automáticamente las actualizaciones disponibles e instalarlas cuando el televisor esté en reposo.","Actualizar automáticamente","Actualizar manualmente"],
        remote:["LG Magic Remote","Aprende a abrir el centro de control y el selector de app con el LG Magic Remote.","Continuar","Omitir"],
        controlLesson:["Centro de control","Mantén pulsado el botón de inicio para abrir el centro de control."],
        switchLesson:["Selector de app","Pulsa dos veces el botón de inicio para cambiar de app."],
        learnMore:["Más información","Personaliza el mando en Ajustes > Mando y dispositivos.\nMás información en github.com/myhades/tvos-suite."]
    },
    fr: {
        chooser:["Incompatible avec « Home Chooser »", "Vous pouvez toujours utiliser l’écran d’accueil de tvOS Suite. Pour utiliser les raccourcis de la télécommande, le centre de contrôle et le sélecteur d’app, supprimez Home Chooser.", "Continuer quand même"],
        setup:["Démarrage rapide","Configurez tvOS Suite ou restaurez une sauvegarde.","Configurer manuellement","Restaurer une sauvegarde"],
        profileName:["Profil par défaut","Choisissez un nom pour le profil par défaut. Vous pourrez ajouter d’autres profils dans Réglages.","Créer le profil par défaut"],
        backup:["Restaurer une sauvegarde","Placez votre sauvegarde dans le dossier ci-dessous. La liste se met à jour automatiquement."],
        password:"Mot de passe de la sauvegarde", incorrect:"Vérifiez le mot de passe, puis réessayez.",
        finishError:["Impossible de terminer la configuration","Réessayez dans quelques instants."],
        importing:"Importation des réglages…", failed:"Impossible de restaurer la sauvegarde", retry:"Vérifiez la sauvegarde, puis réessayez.",
        home:["Écran d’accueil","Utilisez tvOS Suite comme écran d’accueil par défaut. Appuyez sur le bouton principal de la télécommande pour ouvrir tvOS Suite.","Utiliser tvOS Suite","Plus tard"],
        privacy:["Données et confidentialité","L’option « Réduire le suivi » limite la collecte de données de visionnage et l’envoi de rapports de diagnostic par votre téléviseur. Elle contribue aussi à réduire le suivi publicitaire.","Réduire le suivi","Plus tard"],
        analytics:["Analyse","Envoyez des données d’analyse limitées pour améliorer les performances et la stabilité de tvOS Suite. En cas de problème, elles indiquent la fonctionnalité concernée, le type d’erreur et sa fréquence. Elles peuvent aussi indiquer les retards et les images perdues.\n\nL’analyse limitée exclut le nom des apps, les contenus regardés, le texte des notifications et l’heure exacte des incidents.","Envoyer l’analyse limitée","Ne pas envoyer"],
        family:["Commandes de Maison","Connectez Home Assistant à l’aide de l’intégration tvOS Suite. Affichez vos caméras, contrôlez vos accessoires, activez des scènes et recevez des notifications.","Configurer Home Assistant","Plus tard"],
        pair:["Jumeler Home Assistant","Ajoutez l’intégration tvOS Suite dans Home Assistant et saisissez l’adresse indiquée ci-dessous.","Annuler le jumelage"],
        code:["Saisissez le code","Saisissez ce code dans Home Assistant.","Annuler le jumelage"],
        catalog:["Continuez dans Home Assistant","Choisissez les accessoires à utiliser dans Home Assistant. La configuration se poursuivra automatiquement.","Annuler le jumelage"],
        cancel:["Annuler le jumelage ?","Vous pourrez jumeler ce téléviseur avec Home Assistant plus tard dans Réglages.","Revenir"],
        pairError:["Impossible de configurer Home Assistant", "Vérifiez votre connexion réseau et réessayez."],
        offline:"Impossible de jumeler le téléviseur avec Home Assistant. Réessayez plus tard.",
        paired:["Home Assistant jumelé","Vous pouvez maintenant accéder à vos accessoires depuis le centre de contrôle.","Continuer"],
        updates:["Mises à jour automatiques","tvOS Suite peut télécharger automatiquement les mises à jour disponibles et les installer lorsque le téléviseur est en veille.","Mettre à jour automatiquement","Mettre à jour manuellement"],
        remote:["LG Magic Remote","Découvrez comment ouvrir le centre de contrôle et le sélecteur d’app avec votre LG Magic Remote.","Continuer","Ignorer"],
        controlLesson:["Centre de contrôle","Maintenez le bouton principal enfoncé pour ouvrir le centre de contrôle."],
        switchLesson:["Sélecteur d’app","Appuyez deux fois sur le bouton principal pour passer d’une app à l’autre."],
        learnMore:["En savoir plus","Personnalisez votre télécommande dans Réglages > Télécommande et appareils.\nEn savoir plus sur github.com/myhades/tvos-suite."]
    },
    ja: {
        chooser:["「Home Chooser」と互換性がありません", "引き続き tvOS Suite のホーム画面を使用できます。リモコンのショートカット、コントロールセンター、Appスイッチャーを使用するには、Home Chooser を削除してください。", "このまま続ける"],
        setup:["クイックスタート","tvOS Suiteを設定するか、バックアップから復元します。","手動で設定","バックアップから復元"],
        profileName:["デフォルトプロフィール","デフォルトプロフィールに名前を付けてください。ほかのプロフィールはあとで設定で追加できます。","デフォルトプロフィールを作成"],
        backup:["バックアップから復元","バックアップを以下のフォルダに入れてください。リストは自動的に更新されます。"],
        password:"バックアップパスワードを入力", incorrect:"パスワードを確認してから、やり直してください。",
        finishError:["設定を完了できません","しばらくしてからやり直してください。"],
        importing:"設定を読み込み中…", failed:"バックアップを復元できません", retry:"バックアップを確認してから、やり直してください。",
        home:["ホーム画面","tvOS Suiteをデフォルトのホーム画面に設定します。リモコンのホームボタンを押すと、tvOS Suiteが開きます。","tvOS Suiteを使用","今はしない"],
        privacy:["データとプライバシー","“トラッキングを制限”をオンにすると、テレビによる視聴データの収集と診断レポートの送信が制限されます。広告目的のトラッキングを減らすことにも役立ちます。","トラッキングを制限","今はしない"],
        analytics:["解析","限定的な解析データを送信して、tvOS Suiteのパフォーマンスと安定性の向上にご協力ください。問題が発生した場合、解析データには影響を受けた機能、エラーの種類、発生回数が含まれます。遅延やコマ落ちに関する情報が含まれることもあります。\n\n限定的な解析データには、アプリ名、視聴したコンテンツ、通知の内容、問題が発生した正確な時刻は含まれません。","限定的な解析データを送信","送信しない"],
        family:["ホームコントロール","tvOS Suiteのインテグレーションを使ってHome Assistantに接続すると、カメラの映像の確認、アクセサリの操作、シーンの実行、通知の受信ができます。","Home Assistantを設定","今はしない"],
        pair:["Home Assistantをペアリング","Home AssistantでtvOS Suiteのインテグレーションを追加し、以下のアドレスを入力してください。","ペアリングをキャンセル"],
        code:["コードを入力","Home Assistantにこのコードを入力してください。","ペアリングをキャンセル"],
        catalog:["Home Assistantで続ける","Home Assistantで使用するアクセサリを選択してください。完了すると、設定が自動的に続行されます。","ペアリングをキャンセル"],
        cancel:["ペアリングをキャンセルしますか？","あとで“設定”からこのテレビをHome Assistantとペアリングできます。","戻る"],
        pairError:["Home Assistantを設定できません", "ネットワーク接続を確認して、もう一度お試しください。"],
        offline:"Home Assistantとペアリングできません。あとでやり直してください。",
        paired:["Home Assistantとペアリング済み","コントロールセンターからホームのアクセサリにアクセスできるようになりました。","続ける"],
        updates:["自動アップデート","tvOS Suiteは、新しいアップデートを自動的にダウンロードし、テレビの待機中にインストールできます。","自動アップデート","手動でアップデート"],
        remote:["LG Magic Remote","LG Magic Remoteでコントロールセンターとアプリスイッチャーを開く方法を紹介します。","続ける","スキップ"],
        controlLesson:["コントロールセンター","ホームボタンを長押しすると、コントロールセンターが開きます。"],
        switchLesson:["アプリスイッチャー","ホームボタンを2回押すと、アプリを切り替えられます。"],
        learnMore:["詳しい情報","リモコンは“設定”の“リモコンとデバイス”でカスタマイズできます。\n詳しくはgithub.com/myhades/tvos-suiteをご覧ください。"]
    },
    en: {
        chooser:["Not Compatible with “Home Chooser”", "You can still use the tvOS Suite Home Screen. To use remote shortcuts, Control Center, and the App Switcher, remove Home Chooser.", "Continue Anyway"],
        setup:["Quick Start","Set up tvOS Suite or restore from a backup.","Set Up Manually","Restore from Backup"],
        profileName:["Default Profile","Choose a name for the default profile. You can add more profiles later in Settings.","Create Default Profile"],
        backup:["Restore from Backup","Place your backup in the folder below. The list updates automatically."],
        password:"Enter Backup Password", incorrect:"Check the password and try again.",
        finishError:["Couldn’t Finish Setup","Try again in a moment."],
        importing:"Importing Settings…", failed:"Couldn’t Restore Backup", retry:"Check the backup and try again.",
        home:["Home Screen","Make tvOS Suite your default Home Screen. Press the Home button on your remote to open tvOS Suite.","Use tvOS Suite","Not Now"],
        privacy:["Data & Privacy","Reduce Tracking limits the viewing data your TV collects and the diagnostic reports it sends. It also helps limit ad tracking.","Reduce Tracking","Not Now"],
        analytics:["Analytics","Sending limited analytics helps improve the performance and reliability of tvOS Suite. When a problem occurs, reports include the affected feature, the type of error, and how often it occurs. They may also include details about delays and dropped frames.\n\nLimited analytics don’t include app names, what you watch, the content of your notifications or the exact time a problem occurred.","Send Limited Analytics","Don’t Send"],
        family:["Home Controls","Connect to Home Assistant with the companion integration. View cameras, control accessories, run scenes, and receive notifications.","Set Up Home Assistant","Not Now"],
        pair:["Pair Home Assistant","Add the tvOS Suite integration in Home Assistant and enter the address below.","Cancel Pairing"],
        code:["Enter Code","Enter this code in Home Assistant.","Cancel Pairing"],
        catalog:["Continue in Home Assistant","Choose the accessories you want to use in Home Assistant. Setup will continue automatically.","Cancel Pairing"],
        cancel:["Cancel Pairing?","You can pair this TV with Home Assistant later in Settings.","Go Back"],
        pairError:["Couldn’t Set Up Home Assistant", "Check your network connection and try again."],
        offline:"Unable to pair with Home Assistant. Try again later.",
        paired:["Home Assistant Paired","You can now access your home accessories in Control Center.","Continue"],
        updates:["Automatic Updates","tvOS Suite can automatically download updates when they’re available and install them while your TV is in standby.","Update Automatically","Update Manually"],
        remote:["LG Magic Remote", "Learn how to open Control Center and the App Switcher with your LG Magic Remote.", "Continue", "Skip"],
        controlLesson:["Control Center", "Press and hold the Home button to open Control Center."],
        switchLesson:["App Switcher", "Press the Home button twice to switch between apps."],
        learnMore:["Learn More", "To customize your remote, go to Settings > Remote and Devices.\nFor more information, visit github.com/myhades/tvos-suite."]
    },
    "zh-Hans": {
        chooser:["与“Home Chooser”不兼容", "你仍可使用 tvOS Suite 主屏幕。若要使用遥控器快捷操作、控制中心和 App 切换器，请删除 Home Chooser。", "仍要继续"],
        setup:["快速开始","在这台电视上设置 tvOS Suite，或从备份恢复。","手动设置","从备份恢复"],
        profileName:["默认个人资料","为默认个人资料选取名称。你可以稍后在“设置”中添加更多个人资料。","创建默认个人资料"],
        backup:["从备份恢复","将备份放入下方文件夹。列表将自动更新。"],
        password:"输入备份密码", incorrect:"请检查密码后重试。",
        finishError:["无法完成设置","请稍后再试。"],
        importing:"正在导入设置…", failed:"无法恢复备份", retry:"请检查备份后重试。",
        home:["主屏幕","将 tvOS Suite 设为默认主屏幕。按下遥控器上的主页按钮即可打开 tvOS Suite。","使用 tvOS Suite","以后"],
        privacy:["数据与隐私","“减少追踪”可限制电视收集你的观看数据和发送诊断报告，也有助于减少广告追踪。","减少追踪","以后"],
        analytics:["分析","发送有限分析数据有助于提升 tvOS Suite 的性能和稳定性。出现问题时，报告会包含受影响的功能、错误类型和发生次数，还可能包括延迟和掉帧情况。\n\n有限分析数据不包含 App 名称、观看内容、通知正文或问题发生的确切时间。","发送有限分析数据","不发送"],
        family:["家庭控制","通过配套集成连接 Home Assistant。你可以查看摄像头、控制配件、运行场景和接收家庭通知。","设置 Home Assistant","以后"],
        pair:["配对 Home Assistant","在 Home Assistant 中添加 tvOS Suite 集成，然后输入下方的地址。","取消配对"],
        code:["输入代码","在 Home Assistant 中输入下方代码。","取消配对"],
        catalog:["在 Home Assistant 中继续","在 Home Assistant 中选取要使用的配件。完成后，设置助理会自动继续。","取消配对"],
        cancel:["取消配对？","你可以稍后在“设置”中与 Home Assistant 配对。","返回"],
        pairError:["无法设置 Home Assistant", "请检查网络连接，然后再试一次。"],
        offline:"无法与 Home Assistant 配对。请稍后再试。",
        paired:["Home Assistant已配对","现在可以在控制中心访问你的家庭配件。","继续"],
        updates:["自动更新","tvOS Suite 可以在有可用更新时自动下载，并在电视待机时安装。","自动更新","手动更新"],
        remote:["LG Magic Remote", "了解如何使用 LG Magic Remote 打开控制中心和 App 切换器。", "继续", "跳过"],
        controlLesson:["控制中心", "按住主页按钮以打开控制中心。"],
        switchLesson:["App 切换器", "连按两下主页按钮以在 App 之间切换。"],
        learnMore:["进一步了解", "你可以在“设置”>“遥控器与设备”中自定遥控器。\n有关更多信息，请访问 github.com/myhades/tvos-suite。"]
    },
    "zh-Hant": {
        chooser:["與「Home Chooser」不相容", "你仍可使用 tvOS Suite 主畫面。若要使用遙控器快速指令、控制中心和 App 切換器，請刪除 Home Chooser。", "仍要繼續"],
        setup:["快速開始","在這部電視上設定 tvOS Suite，或從備份回復。","手動設定","從備份回復"],
        profileName:["預設個人檔案","為預設個人檔案命名。你可以稍後在「設定」中加入更多個人檔案。","建立預設個人檔案"],
        backup:["從備份回復","將備份放入下方檔案夾。列表會自動更新。"],
        password:"輸入備份密碼", incorrect:"請檢查密碼後再試一次。",
        finishError:["無法完成設定","請稍後再試。"],
        importing:"正在匯入設定…", failed:"無法回復備份", retry:"請檢查備份後再試一次。",
        home:["主畫面","將 tvOS Suite 設為預設主畫面。按下遙控器上的主畫面按鈕即可打開 tvOS Suite。","使用 tvOS Suite","稍後再說"],
        privacy:["資料與隱私權","「減少追蹤」可限制電視收集你的觀看資料和傳送診斷報告，也有助於減少廣告追蹤。","減少追蹤","稍後再說"],
        analytics:["分析","傳送有限分析資料有助於提升 tvOS Suite 的效能和穩定性。發生問題時，報告會包含受影響的功能、錯誤類型和發生次數，也可能包含延遲和掉格情形。\n\n有限分析資料不包含 App 名稱、觀看內容、通知內容或問題發生的確切時間。","傳送有限分析資料","不要傳送"],
        family:["家庭控制","透過配套整合連接 Home Assistant。你可以檢視攝影機、控制配件、執行情境和接收家庭通知。","設定 Home Assistant","稍後再說"],
        pair:["配對 Home Assistant","在 Home Assistant 中加入 tvOS Suite 整合，然後輸入下方的位址。","取消配對"],
        code:["輸入代碼","在 Home Assistant 中輸入下方代碼。","取消配對"],
        catalog:["在 Home Assistant 中繼續","在 Home Assistant 中選擇要使用的配件。完成後，設定輔助程式會自動繼續。","取消配對"],
        cancel:["取消配對？","你可以稍後在「設定」中與 Home Assistant 配對。","返回"],
        pairError:["無法設定 Home Assistant", "請檢查網路連線，然後再試一次。"],
        offline:"無法與 Home Assistant 配對。請稍後再試。",
        paired:["Home Assistant已配對","現在可以在控制中心取用家庭配件。","繼續"],
        updates:["自動更新","tvOS Suite 可以自動下載可用的更新，並在電視待機時安裝。","自動更新","手動更新"],
        remote:["LG Magic Remote", "瞭解如何使用 LG Magic Remote 打開控制中心和 App 切換器。", "繼續", "略過"],
        controlLesson:["控制中心", "按住主畫面按鈕來打開控制中心。"],
        switchLesson:["App 切換器", "按兩下主畫面按鈕來切換 App。"],
        learnMore:["進一步瞭解", "你可以在「設定」>「遙控器與裝置」中自訂遙控器。\n如需更多資訊，請前往 github.com/myhades/tvos-suite。"]
    },
    de: {
        chooser:["Nicht mit „Home Chooser“ kompatibel", "Du kannst den Home-Bildschirm von tvOS Suite weiterhin verwenden. Entferne Home Chooser, um die Kurzbefehle der Fernbedienung, das Kontrollzentrum und den App-Umschalter zu verwenden.", "Trotzdem fortfahren"],
        setup:["Schnellstart","Richte tvOS Suite auf diesem Fernseher ein oder stelle es aus einem Backup wieder her.","Manuell konfigurieren","Aus Backup wiederherstellen"],
        profileName:["Standardprofil","Wähle einen Namen für das Standardprofil. Weitere Profile kannst du später in den Einstellungen hinzufügen.","Standardprofil erstellen"],
        backup:["Backup wiederherstellen","Lege dein Backup im folgenden Ordner ab. Die Liste wird automatisch aktualisiert."],
        password:"Backup-Passwort eingeben", incorrect:"Prüfe das Passwort und versuche es erneut.",
        finishError:["Konfiguration fehlgeschlagen","Versuche es gleich noch einmal."],
        importing:"Einstellungen werden importiert…", failed:"Backup konnte nicht wiederhergestellt werden", retry:"Prüfe das Backup und versuche es erneut.",
        home:["Home-Bildschirm","Lege tvOS Suite als Home-Bildschirm fest. Drücke die Home-Taste auf der Fernbedienung, um tvOS Suite zu öffnen.","tvOS Suite verwenden","Später"],
        privacy:["Daten & Datenschutz","„Tracking reduzieren“ schränkt ein, welche Daten dein Fernseher über dein Sehverhalten erfasst und welche Diagnoseberichte er sendet. Damit lässt sich auch das Tracking zu Werbezwecken reduzieren.","Tracking reduzieren","Später"],
        analytics:["Analyse","Sende eingeschränkte Analysedaten, um die Leistung und Zuverlässigkeit von tvOS Suite zu verbessern. Bei Problemen enthalten die Berichte die betroffene Funktion, die Fehlerart und die Häufigkeit. Sie können auch Verzögerungen und ausgelassene Bilder erfassen.\n\nDie Berichte enthalten keine App-Namen, angesehenen Inhalte oder Mitteilungstexte. Auch der genaue Zeitpunkt des Problems wird nicht erfasst.","Eingeschränkte Analyse senden","Nicht senden"],
        family:["Zuhause steuern","Verbinde Home Assistant über die zugehörige Integration. Sieh Kameras an, steuere Geräte, aktiviere Szenen und erhalte Mitteilungen.","Home Assistant einrichten","Später"],
        pair:["Home Assistant koppeln","Füge in Home Assistant die Integration „tvOS Suite“ hinzu und gib die folgende Adresse ein.","Koppeln abbrechen"],
        code:["Code eingeben","Gib diesen Code in Home Assistant ein.","Koppeln abbrechen"],
        catalog:["In Home Assistant fortfahren","Wähle in Home Assistant das gewünschte Zubehör aus. Die Konfiguration wird dann automatisch fortgesetzt.","Koppeln abbrechen"],
        cancel:["Koppeln abbrechen?","Du kannst diesen Fernseher später in den Einstellungen mit Home Assistant koppeln.","Zurück"],
        pairError:["Home Assistant konnte nicht eingerichtet werden", "Überprüfe deine Netzwerkverbindung und versuche es erneut."],
        offline:"Koppeln mit Home Assistant nicht möglich. Versuche es später erneut.",
        paired:["Home Assistant gekoppelt","Du kannst jetzt im Kontrollzentrum auf deine Geräte zugreifen.","Weiter"],
        updates:["Automatische Updates","tvOS Suite kann verfügbare Updates automatisch laden und installieren, wenn der Fernseher im Standby ist.","Automatisch aktualisieren","Manuell aktualisieren"],
        remote:["LG Magic Remote", "Erfahre, wie du mit der LG Magic Remote das Kontrollzentrum und den App-Umschalter öffnest.", "Weiter", "Überspringen"],
        controlLesson:["Kontrollzentrum", "Halte die Home-Taste gedrückt, um das Kontrollzentrum zu öffnen."],
        switchLesson:["App-Umschalter", "Drücke zweimal die Home-Taste, um zwischen Apps zu wechseln."],
        learnMore:["Weitere Informationen", "Passe deine Fernbedienung unter „Einstellungen“ > „Fernbedienung und Geräte“ an. Weitere Informationen findest du unter github.com/myhades/tvos-suite."]
    }
}

// Apply launcher spacing to copy only, never to addresses, PINs or filenames.
function localized(language, spaced) {
    var source = copy[language];
    if (language !== 'zh-Hans' && language !== 'zh-Hant') return source;
    function format(s) {
        return spaced(s.replace(/([\u3400-\u9fff]) ([a-zA-Z0-9])/g, '$1$2')
                       .replace(/([a-zA-Z0-9]) ([\u3400-\u9fff])/g, '$1$2'));
    }
    var result = {};
    Object.keys(source).forEach(function (key) {
        var value = source[key];
        result[key] = Array.isArray(value) ? value.map(format) : format(value);
    });
    return result;
}

var symbols = {setup:"sparkles.tv", profileName:"house.fill", backup:"externaldrive.badge.timemachine", home:"home-screen",
               privacy:"privacy.handshake", analytics:"analytics", pair:"house.fill", catalog:"house.fill", code:"lock.fill",
               paired:"checkmark.circle.fill", updates:"gearshape.arrow.triangle.2.circlepath"}

var panels = ["setup","profileName","backup","home","privacy","analytics","family","pair","code","catalog","paired","updates","remote"];
var labels = {
    "zh-Hans":["语言","国家或地区","更多国家和地区"],
    "zh-Hant":["語言","國家或地區","更多國家和地區"],
    en:["Language","Country or Region","More Countries and Regions"],
    ja:["言語","国または地域","その他の国と地域"],
    es:["Idioma","País o región","Más países y regiones"],
    fr:["Langue","Pays ou région","Autres pays et régions"],
    de:["Sprache","Land oder Region","Weitere Länder und Regionen"]
}
