"""Builds Resources/<lang>.lproj/help.md from the Android app's raw*/help.md (nine # sections each).
Paragraphs that say Android things (TalkBack, Menu key, Movies folder, Android installs)
are replaced with the iOS wording below; the rest stays as the translators wrote it.

    python tools/build_help.py [path/to/android/app/src/main/res]
"""
import re
import sys
from pathlib import Path
from android_strings import EXTRA, ORDER

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_RES = ROOT.parent / "accessible-IPTV-client-Android" / "app" / "src" / "main" / "res"
LANGS = {"": "en", "ar": "ar", "de": "de", "es": "es", "fr": "fr", "hi": "hi", "hu": "hu", "it": "it",
         "ja": "ja", "pl": "pl", "pt-rBR": "pt-BR", "ru": "ru", "tr": "tr", "zh-rCN": "zh-Hans"}

# Per section of the Android help (Start, Main screen, More, Items, Guide, Player, Recordings,
# Settings, Updates), what each paragraph becomes: an iOS replacement key, KEEP the translation,
# EPISODES (the Previous / Next episode paragraph without Android's remote keys), or DROP.
# Sections are matched rather than global paragraph numbers: the translations do not carry
# Android-only lines (Xtream backup servers) in the same places as the English help.
# Paragraphs past a section's rule (DROP_REST) are Android-only and left out.
KEEP, DROP = "keep", "drop"
SECTIONS = [
    ["s1", KEEP],
    ["s3", "s4", "s5", "s6"],
    # More: second paragraph is named favourite lists (parity batch 3).
    ["s8", KEEP],
    [KEEP, "s11"],
    # Guide: Android's Add to calendar opens a calendar app; iOS shares an .ics file instead.
    # First paragraph is Guide by time (parity batch 2); last is saved programme
    # searches (parity batch 3).
    [KEEP, KEEP, KEEP, "CALENDAR", KEEP, KEEP],
    # Player: one shared provider stream per device is Android-only; "cast" follows s20.
    # Last two: the Mute paragraph stays out (as before); the network casting
    # paragraph (parity batch 4) becomes NETCAST with the iOS discovery story.
    ["s15", "s16", KEEP, "s18", KEEP, "s20", DROP, "EPISODES", KEEP, DROP, "NETCAST"],
    # Recordings: first two paragraphs are Record Daily/Weekly/Series and the recording
    # connection limits (parity batch 2); the recording library paragraph (batch 3) sits
    # before HLS requests one at a time, which is Android-only. Last paragraph is the
    # named saved playback queues (parity batch 5).
    [KEEP, KEEP, "s22", "s23", KEEP, KEEP, DROP, KEEP, KEEP],
    ["s26"],
    ["s28"],
]

CALENDAR = {
    'en': 'A programme’s actions include Add to Calendar: it shares a calendar file with the title, channel and times. Choose Calendar to add it.',
    'ar': 'من إجراءات البرنامج إضافة إلى التقويم: يشارك ملف تقويم فيه العنوان والقناة والأوقات. اختر التقويم لإضافته.',
    'de': 'Zu den Aktionen einer Sendung gehört Zum Kalender hinzufügen: Es teilt eine Kalenderdatei mit Titel, Sender und Zeiten. Wähle Kalender, um sie hinzuzufügen.',
    'es': 'Las acciones de un programa incluyen Añadir al calendario: comparte un archivo de calendario con el título, el canal y las horas. Elige Calendario para añadirlo.',
    'fr': 'Les actions d’un programme comprennent Ajouter au calendrier : un fichier de calendrier avec le titre, la chaîne et les horaires est partagé. Choisissez Calendrier pour l’ajouter.',
    'hi': 'कार्यक्रम की कार्रवाइयों में कैलेंडर में जोड़ें है: यह शीर्षक, चैनल और समय वाली कैलेंडर फ़ाइल साझा करता है। जोड़ने के लिए कैलेंडर चुनें।',
    'hu': 'A műsor műveletei között van a Hozzáadás a naptárhoz: megoszt egy naptárfájlt a címmel, a csatornával és az időpontokkal. A hozzáadáshoz válassza a Naptárt.',
    'it': 'Tra le azioni di un programma c’è Aggiungi al calendario: condivide un file di calendario con titolo, canale e orari. Scegli Calendario per aggiungerlo.',
    'ja': '番組の操作にはカレンダーに追加があります。タイトル、チャンネル、時刻を含むカレンダーファイルを共有します。カレンダーを選ぶと追加されます。',
    'pl': 'Wśród akcji programu jest Dodaj do kalendarza: udostępnia plik kalendarza z tytułem, kanałem i godzinami. Wybierz Kalendarz, aby go dodać.',
    'pt-BR': 'As ações de um programa incluem Adicionar ao calendário: compartilha um arquivo de calendário com o título, o canal e os horários. Escolha Calendário para adicioná-lo.',
    'ru': 'Среди действий передачи есть Добавить в календарь: открывается отправка файла календаря с названием, каналом и временем. Выберите Календарь, чтобы добавить его.',
    'tr': 'Bir programın işlemleri arasında Takvime ekle vardır: başlık, kanal ve saatleri içeren bir takvim dosyası paylaşır. Eklemek için Takvim’i seçin.',
    'zh-Hans': '节目的操作中有“添加到日历”：它会共享一个包含标题、频道和时间的日历文件。选择“日历”即可添加。',
}

EPISODES = {
    'en': 'An episode has Previous episode and Next episode buttons. With Play the next episode automatically on in Settings, the next episode starts 10 seconds after one ends; Play now starts it at once, Cancel stops it.',
    'ar': 'للحلقة زرّا الحلقة السابقة والحلقة التالية. عند تفعيل تشغيل الحلقة التالية تلقائيًا في الإعدادات، تبدأ الحلقة التالية بعد 10 ثوانٍ من انتهاء الحلقة؛ تشغيل الآن يبدأها فورًا، وإلغاء يوقفها.',
    'de': 'Eine Folge hat die Schaltflächen Vorherige Folge und Nächste Folge. Ist in den Einstellungen Nächste Folge automatisch abspielen an, startet die nächste Folge 10 Sekunden nach dem Ende; Jetzt abspielen startet sie sofort, Abbrechen hält sie an.',
    'es': 'Un episodio tiene los botones Episodio anterior y Episodio siguiente. Con Reproducir el siguiente episodio automáticamente activado en Ajustes, el siguiente episodio empieza 10 segundos después de que termine uno; Reproducir ahora lo inicia al momento y Cancelar lo detiene.',
    'fr': 'Un épisode a les boutons Épisode précédent et Épisode suivant. Avec Lire automatiquement l’épisode suivant activé dans les Réglages, l’épisode suivant démarre 10 secondes après la fin d’un épisode ; Lire maintenant le lance tout de suite, Annuler l’arrête.',
    'hi': 'एपिसोड में पिछला एपिसोड और अगला एपिसोड बटन होते हैं। सेटिंग्स में अगला एपिसोड अपने आप चलाएँ चालू हो, तो एपिसोड खत्म होने के 10 सेकंड बाद अगला शुरू होता है; अभी चलाएँ उसे तुरंत शुरू करता है, रद्द करें रोक देता है।',
    'hu': 'Az epizódnak Előző epizód és Következő epizód gombja van. Ha a Beállításokban be van kapcsolva a Következő epizód automatikus lejátszása, egy epizód vége után 10 másodperccel indul a következő; a Lejátszás most azonnal elindítja, a Mégse leállítja.',
    'it': 'Un episodio ha i pulsanti Episodio precedente ed Episodio successivo. Con Riproduci automaticamente l’episodio successivo attivo nelle Impostazioni, l’episodio successivo parte 10 secondi dopo la fine; Riproduci ora lo avvia subito, Annulla lo ferma.',
    'ja': 'エピソードには前のエピソードと次のエピソードのボタンがあります。設定で次のエピソードを自動再生をオンにすると、エピソードの終了から10秒後に次のエピソードが始まります。今すぐ再生ですぐに始まり、キャンセルで止まります。',
    'pl': 'Odcinek ma przyciski Poprzedni odcinek i Następny odcinek. Gdy w Ustawieniach włączone jest Automatycznie odtwarzaj następny odcinek, następny odcinek startuje 10 sekund po końcu poprzedniego; Odtwórz teraz uruchamia go od razu, Anuluj zatrzymuje.',
    'pt-BR': 'Um episódio tem os botões Episódio anterior e Próximo episódio. Com Reproduzir o próximo episódio automaticamente ativado em Configurações, o próximo episódio começa 10 segundos após o fim de um; Reproduzir agora começa na hora, Cancelar interrompe.',
    'ru': 'У серии есть кнопки Предыдущая серия и Следующая серия. Если в Настройках включено Автоматически воспроизводить следующую серию, следующая серия начнётся через 10 секунд после окончания; Воспроизвести сейчас запускает её сразу, Отмена останавливает.',
    'tr': 'Bir bölümde Önceki bölüm ve Sonraki bölüm düğmeleri vardır. Ayarlar’da Sonraki bölümü otomatik oynat açıksa, bir bölüm bittikten 10 saniye sonra sonraki başlar; Şimdi oynat hemen başlatır, İptal durdurur.',
    'zh-Hans': '剧集有“上一集”和“下一集”按钮。在设置中开启“自动播放下一集”后，一集结束 10 秒后开始播放下一集；“立即播放”马上开始，“取消”则停止。',
}

NETCAST = {
    'en': 'Playback destination also lists Kodi and Sonos found on your network, each with its type. Choose one and the device plays the stream itself, so this device lets go of its connection. Pause works on the device; choosing This device stops casting and playback returns here. DLNA renderers and Roku players are found by network search on Android and desktop, but iOS only allows that search to apps with a special Apple entitlement, so here they are added by address from the same list: for DLNA enter the renderer’s description address, for Sonos, Roku or Kodi its address. The first time, iOS asks to allow local network access: casting needs it to reach devices on your network. Roku plays HLS and MP4 only, not MPEG-TS. Kodi must allow remote control over HTTP. This device and the renderer must be on the same network.',
    'ar': 'تسرد وجهة التشغيل أيضًا Kodi وSonos الموجودين على شبكتك، كلٌّ مع نوعه. اختر جهازًا فيشغّل البث بنفسه، فيترك هذا الجهاز اتصاله. يعمل الإيقاف المؤقت على الجهاز؛ واختيار هذا الجهاز يوقف البث وتعود المشاهدة إلى هنا. تُكتشف أجهزة DLNA ومشغلات Roku بالبحث على الشبكة في Android وسطح المكتب، لكن iOS لا يسمح بهذا البحث إلا للتطبيقات ذات تصريح خاص من Apple، لذا تُضاف هنا بالعنوان من القائمة نفسها: لـ DLNA أدخل عنوان وصف الجهاز، ولـ Sonos أو Roku أو Kodi عنوانه. في المرة الأولى يطلب iOS السماح بالوصول إلى الشبكة المحلية: البث يحتاجه للوصول إلى الأجهزة على شبكتك. يشغّل Roku ‏HLS وMP4 فقط، لا MPEG-TS. يجب أن يسمح Kodi بالتحكم عن بعد عبر HTTP. يجب أن يكون هذا الجهاز والعارض على الشبكة نفسها.',
    'de': 'Das Wiedergabeziel listet auch Kodi und Sonos in deinem Netzwerk, jeweils mit Typ. Wähle eines, und das Gerät spielt den Stream selbst, sodass dieses Gerät seine Verbindung loslässt. Pause wirkt auf dem Gerät; Dieses Gerät wählen beendet die Übertragung, und die Wiedergabe kehrt hierher zurück. DLNA-Renderer und Roku-Player werden unter Android und auf dem Desktop per Netzwerksuche gefunden, aber iOS erlaubt diese Suche nur Apps mit einer besonderen Apple-Berechtigung, daher werden sie hier aus derselben Liste per Adresse hinzugefügt: für DLNA die Beschreibungsadresse des Renderers, für Sonos, Roku oder Kodi seine Adresse. Beim ersten Mal fragt iOS um Zugriff auf das lokale Netzwerk: Cast braucht ihn, um Geräte in deinem Netzwerk zu erreichen. Roku spielt nur HLS und MP4, kein MPEG-TS. Kodi muss die Fernsteuerung über HTTP erlauben. Dieses Gerät und der Renderer müssen im selben Netzwerk sein.',
    'es': 'Destino de reproducción también enumera Kodi y Sonos encontrados en tu red, cada uno con su tipo. Elige uno y el dispositivo reproduce la transmisión por sí mismo, así este dispositivo suelta su conexión. La pausa funciona en el dispositivo; elegir Este dispositivo detiene el envío y la reproducción vuelve aquí. Los receptores DLNA y los reproductores Roku se encuentran buscando en la red en Android y en el escritorio, pero iOS solo permite esa búsqueda a apps con un permiso especial de Apple, así que aquí se añaden por dirección desde la misma lista: para DLNA, la dirección de descripción del receptor; para Sonos, Roku o Kodi, su dirección. La primera vez, iOS pide permiso para la red local: la transmisión lo necesita para llegar a los dispositivos de tu red. Roku reproduce solo HLS y MP4, no MPEG-TS. Kodi debe permitir el control remoto por HTTP. Este dispositivo y el receptor deben estar en la misma red.',
    'fr': 'Destination de lecture liste aussi Kodi et Sonos trouvés sur votre réseau, chacun avec son type. Choisissez-en un et l’appareil lit le flux lui-même, cet appareil lâche donc sa connexion. La pause agit sur l’appareil ; choisir Cet appareil arrête l’envoi et la lecture revient ici. Les lecteurs DLNA et Roku se trouvent par recherche réseau sur Android et sur ordinateur, mais iOS ne permet cette recherche qu’aux apps disposant d’une autorisation spéciale d’Apple ; ici, ils s’ajoutent donc par adresse depuis la même liste : pour DLNA, l’adresse de description du lecteur ; pour Sonos, Roku ou Kodi, son adresse. La première fois, iOS demande l’accès au réseau local : la diffusion en a besoin pour atteindre les appareils de votre réseau. Roku lit uniquement HLS et MP4, pas MPEG-TS. Kodi doit autoriser le contrôle à distance par HTTP. Cet appareil et le lecteur doivent être sur le même réseau.',
    'hi': 'प्लेबैक गंतव्य आपके नेटवर्क पर मिले Kodi और Sonos को भी उनके प्रकार के साथ सूचीबद्ध करता है. एक चुनें और डिवाइस स्ट्रीम स्वयं चलाता है, इसलिए यह डिवाइस अपना कनेक्शन छोड़ देता है. पॉज़ डिवाइस पर काम करता है; यह डिवाइस चुनने से भेजना बंद हो जाता है और प्लेबैक यहाँ लौट आता है. DLNA रेंडरर और Roku प्लेयर Android और डेस्कटॉप पर नेटवर्क खोज से मिलते हैं, लेकिन iOS यह खोज केवल Apple के विशेष अधिकार वाले ऐप्स को देता है, इसलिए यहाँ वे उसी सूची से पते द्वारा जोड़े जाते हैं: DLNA के लिए रेंडरर का विवरण पता, Sonos, Roku या Kodi के लिए उसका पता. पहली बार iOS स्थानीय नेटवर्क की अनुमति माँगता है: कास्ट को आपके नेटवर्क के डिवाइसों तक पहुँचने के लिए इसकी ज़रूरत है. Roku केवल HLS और MP4 चलाता है, MPEG-TS नहीं. Kodi को HTTP पर रिमोट कंट्रोल की अनुमति देनी होगी. यह डिवाइस और रेंडरर एक ही नेटवर्क पर होने चाहिए.',
    'hu': 'A lejátszási cél a hálózaton talált Kodit és Sonost is felsorolja, típusukkal. Válasszon egyet, és az eszköz maga játssza le a streamet, így ez az eszköz elengedi a kapcsolatát. A szünet az eszközön működik; az Ez az eszköz választása leállítja a küldést, és a lejátszás visszatér ide. A DLNA-megjelenítők és Roku-lejátszók Androidon és asztali gépen hálózati kereséssel találhatók meg, de az iOS ezt a keresést csak külön Apple-jogosultsággal rendelkező alkalmazásoknak engedi, ezért itt ugyanabból a listából címmel adhatók hozzá: DLNA esetén a megjelenítő leírásának címe, Sonos, Roku vagy Kodi esetén a címe. Első alkalommal az iOS engedélyt kér a helyi hálózathoz: az átküldésnek szüksége van rá a hálózati eszközök eléréséhez. A Roku csak HLS-t és MP4-et játszik, MPEG-TS-t nem. A Kodinak engedélyeznie kell a HTTP-n keresztüli távirányítást. Ennek az eszköznek és a megjelenítőnek ugyanazon a hálózaton kell lennie.',
    'it': 'Destinazione di riproduzione elenca anche Kodi e Sonos trovati sulla tua rete, ciascuno con il suo tipo. Scegline uno e il dispositivo riproduce lo stream da sé, così questo dispositivo lascia la sua connessione. La pausa agisce sul dispositivo; scegliere Questo dispositivo interrompe l’invio e la riproduzione torna qui. Renderer DLNA e lettori Roku si trovano con la ricerca in rete su Android e sul desktop, ma iOS consente quella ricerca solo alle app con uno speciale permesso Apple, quindi qui si aggiungono per indirizzo dalla stessa lista: per DLNA l’indirizzo di descrizione del renderer, per Sonos, Roku o Kodi il suo indirizzo. La prima volta iOS chiede l’accesso alla rete locale: la trasmissione ne ha bisogno per raggiungere i dispositivi sulla tua rete. Roku riproduce solo HLS e MP4, non MPEG-TS. Kodi deve consentire il controllo remoto tramite HTTP. Questo dispositivo e il renderer devono essere sulla stessa rete.',
    'ja': '再生先には、ネットワーク上で見つかった Kodi と Sonos も種類とともに表示されます。選ぶとデバイス自体がストリームを再生し、このデバイスは接続を手放します。一時停止はデバイスに作用します。このデバイスを選ぶと送信が止まり、再生はここに戻ります。DLNA レンダラーと Roku プレーヤーは Android とデスクトップではネットワーク検索で見つかりますが、iOS では Apple の特別な権限を持つアプリにしかその検索が許可されないため、ここでは同じリストからアドレスで追加します。DLNA はレンダラーの説明アドレス、Sonos、Roku、Kodi はそのアドレスを入力してください。初回は iOS がローカルネットワークへのアクセス許可を求めます。キャストにはネットワーク上のデバイスへ届くために必要です。Roku は HLS と MP4 のみ再生し、MPEG-TS は再生しません。Kodi は HTTP によるリモート制御を許可する必要があります。このデバイスとレンダラーは同じネットワーク上にある必要があります。',
    'pl': 'Miejsce odtwarzania wymienia też znalezione w twojej sieci Kodi i Sonos, każde z typem. Wybierz jedno, a urządzenie samo odtwarza strumień, więc to urządzenie zwalnia swoje połączenie. Pauza działa na urządzeniu; wybranie To urządzenie zatrzymuje wysyłanie, a odtwarzanie wraca tutaj. Renderery DLNA i odtwarzacze Roku znajdują się przez wyszukiwanie w sieci na Androidzie i komputerze, ale iOS pozwala na to wyszukiwanie tylko aplikacjom ze specjalnym uprawnieniem Apple, więc tutaj dodaje się je po adresie z tej samej listy: dla DLNA adres opisu renderera, dla Sonos, Roku lub Kodi jego adres. Za pierwszym razem iOS prosi o dostęp do sieci lokalnej: przesyłanie potrzebuje go, aby sięgać urządzeń w twojej sieci. Roku odtwarza tylko HLS i MP4, nie MPEG-TS. Kodi musi pozwalać na zdalne sterowanie przez HTTP. To urządzenie i renderer muszą być w tej samej sieci.',
    'pt-BR': 'Destino de reprodução também lista Kodi e Sonos encontrados na sua rede, cada um com seu tipo. Escolha um e o dispositivo reproduz a transmissão por conta própria, então este dispositivo solta sua conexão. A pausa funciona no dispositivo; escolher Este aparelho para o envio e a reprodução volta para cá. Renderizadores DLNA e reprodutores Roku são encontrados por busca na rede no Android e no desktop, mas o iOS só permite essa busca a apps com um direito especial da Apple, então aqui eles são adicionados por endereço na mesma lista: para DLNA, o endereço de descrição do renderizador; para Sonos, Roku ou Kodi, o endereço dele. Na primeira vez, o iOS pede acesso à rede local: a transmissão precisa dele para alcançar os aparelhos da sua rede. O Roku reproduz apenas HLS e MP4, não MPEG-TS. O Kodi precisa permitir controle remoto por HTTP. Este aparelho e o renderizador devem estar na mesma rede.',
    'ru': 'Устройство воспроизведения также перечисляет найденные в вашей сети Kodi и Sonos с указанием типа. Выберите устройство, и оно само воспроизведёт поток, а это устройство отпустит своё соединение. Пауза действует на устройстве; выбор «Это устройство» останавливает отправку, и воспроизведение возвращается сюда. Рендереры DLNA и плееры Roku находятся поиском по сети на Android и компьютере, но iOS разрешает такой поиск только приложениям со специальным правом Apple, поэтому здесь они добавляются по адресу из того же списка: для DLNA — адрес описания рендерера, для Sonos, Roku или Kodi — его адрес. При первом использовании iOS просит доступ к локальной сети: он нужен трансляции, чтобы достигать устройств в вашей сети. Roku воспроизводит только HLS и MP4, а не MPEG-TS. В Kodi должно быть разрешено удалённое управление по HTTP. Это устройство и рендерер должны быть в одной сети.',
    'tr': 'Oynatma hedefi, ağınızda bulunan Kodi ve Sonos’u da türleriyle listeler. Birini seçin; cihaz akışı kendisi oynatır, böylece bu cihaz bağlantısını bırakır. Duraklatma cihazda çalışır; Bu cihazı seçmek göndermeyi durdurur ve oynatma buraya döner. DLNA işleyiciler ve Roku oynatıcılar Android ile masaüstünde ağ aramasıyla bulunur, ancak iOS bu aramaya yalnızca özel Apple yetkisine sahip uygulamalarda izin verir; bu yüzden burada aynı listeden adres ile eklenirler: DLNA için işleyicinin açıklama adresi, Sonos, Roku veya Kodi için adresi. İlk seferde iOS yerel ağ erişimi ister: yayın, ağınızdaki cihazlara ulaşmak için buna ihtiyaç duyar. Roku yalnızca HLS ve MP4 oynatır, MPEG-TS oynatmaz. Kodi’nin HTTP üzerinden uzaktan denetime izin vermesi gerekir. Bu cihaz ve işleyici aynı ağda olmalıdır.',
    'zh-Hans': '播放目标还会列出在网络上找到的 Kodi 和 Sonos,并标明类型。选择一台后,设备自行播放流,此设备随即释放其连接。暂停作用于设备;选择“此设备”可停止发送,播放回到这里。DLNA 渲染器和 Roku 播放器在 Android 和桌面端可通过网络搜索找到,但 iOS 仅允许拥有 Apple 特殊权限的应用进行这种搜索,因此在这里从同一列表按地址添加:DLNA 输入渲染器的描述地址,Sonos、Roku 或 Kodi 输入其地址。首次使用时,iOS 会请求本地网络访问权限:投屏需要它才能访问网络上的设备。Roku 仅播放 HLS 和 MP4,不播放 MPEG-TS。Kodi 必须允许通过 HTTP 远程控制。此设备和渲染器必须位于同一网络。',
}

IOS = {
    "en": {
        "s1": "Open Settings, then Sources. Add an Xtream login, an M3U URL, an M3U file, or a Stalker portal (address and MAC). Xtream and Stalker bring their own guide. An M3U that names its guide brings it too; otherwise add its guide URL. A whole Xtream panel link pasted as the server fills in the login.",
        "s4": "Below: Live TV, Movies, Series. Then On now, Guide search, Recordings, More.",
        "s8": "Previous channel, Recently watched, Go to channel number, Refresh sources, Refresh guide, Account, Settings, Check for updates, Help.",
        "s3": "Search is at the top. It searches every group in the section; exact names come first. Voice, next to it, fills it by speech. Clear empties it.",
        "s5": "Categories open first. Choose a category to see its channels; All is an explicit choice. On iPhone and iPad, the tabs are Browse, Guide, Recordings and Settings. On iPad, Apple TV and Vision Pro, categories appear on the left. Both lists have headings. Picking a category moves you to its channels.",
        "s6": "Number keys on a keyboard jump to that channel number.",
        "s11": "Actions rotor: play in another app, favourite, details, guide, record or stop recording, download. Without VoiceOver: touch and hold. On Apple TV: hold Select.",
        "s15": "On iPhone and iPad, Minimize keeps playback running in a miniplayer above the tabs. Tap its title or video to expand it. Pause and Stop playback are separate controls. The expanded player has Audio, Subtitles, Record, Playback destination, AirPlay and Full screen. Keys: A for audio, S for subtitles, F for full screen, Escape to minimize. With VoiceOver, a two-finger double tap plays and pauses.",
        "s16": "Full screen hides the buttons. A tap, Escape or the remote’s Back button brings them back.",
        "s18": "Text subtitles from the stream, such as closed captions and teletext, show under the video. They are spoken, like SRT and WebVTT subtitle files, unless Speak subtitles is off in Settings. Picture subtitles stay in the image and cannot be spoken.",
        "s20": "A live stream that drops reconnects by itself. Sound keeps playing with the screen locked. Settings, Copy playback log copies buffering and reconnect details since launch, for a problem report.",
        "cast": "Playback destination sends the stream to a Chromecast on the same network. AirPlay, next to it, sends the sound to an Apple TV, HomePod or speaker; the picture stays on this device. To put the picture on a television, use Screen Mirroring in Control Center.",
        "s22": "Saved in the Files app: On My iPhone (or iPad), Accessible IPTV, Recordings. Recordings in progress are listed first; activate one to stop it.",
        "s23": "Scheduled recordings run 2 minutes past the end. Change the minutes before and after in Settings. The app stays awake in the background while it records, and when a recording starts within six hours. If the app was closed, a notification at the start time asks you to open it.",
        "s26": "Export settings saves sources, logins, favourites and options to a file. Import settings loads one from this device, another one, or the Android app. Language opens this app’s page in the Settings app.",
        "s28": "The app checks for a new version once a day. More, Check for updates checks now. Install opens AltStore, which installs it. AltStore PAL cannot install this app. If you only have AltStore PAL, or no AltStore, Install opens the download page.",
        "carplay": "CarPlay lists favourite and recently watched live channels and plays their sound. It needs a build signed with Apple’s CarPlay audio permission.",
        "tv": "Apple TV has no voice search, M3U files or settings files. The system can clear the app’s storage; lists and the guide then download again, and recordings can be lost.",
    },
    "de": {
        "s1": "Öffne Einstellungen, dann Quellen. Füge einen Xtream-Zugang, eine M3U-URL, eine M3U-Datei oder ein Stalker-Portal (Adresse und MAC) hinzu. Xtream und Stalker bringen ihr Programm mit. Eine M3U, die ihr Programm nennt, bringt es ebenfalls mit; sonst füge ihre Programm-URL hinzu. Ein kompletter Xtream-Panel-Link im Feld Server füllt den Zugang aus.",
        "s4": "Darunter: Live-TV, Filme, Serien. Dann Jetzt, Programmsuche, Aufnahmen, Mehr.",
        "s8": "Vorheriger Sender, Zuletzt gesehen, Zu Sendernummer, Quellen aktualisieren, Programm aktualisieren, Konto, Einstellungen, Nach Updates suchen, Hilfe.",
        "s3": "Suchen ist oben. Es durchsucht alle Gruppen des Bereichs; exakte Namen zuerst. Sprache daneben füllt es per Spracheingabe. Löschen leert es.",
        "s5": "Zuerst erscheinen Kategorien. Wähle eine Kategorie für ihre Sender; Alle muss ausdrücklich gewählt werden. Auf iPhone und iPad gibt es die Tabs Durchsuchen, Programm, Aufnahmen und Einstellungen. Auf iPad, Apple TV und Vision Pro stehen Kategorien links. Beide Listen haben Überschriften. Eine Kategorie wählen führt zu ihren Sendern.",
        "s6": "Zifferntasten einer Tastatur springen zu dieser Sendernummer.",
        "s11": "Aktionen-Rotor: in anderer App abspielen, Favorit, Details, Programm, aufnehmen oder Aufnahme stoppen, herunterladen. Ohne VoiceOver: gedrückt halten. Auf Apple TV: Auswahltaste gedrückt halten.",
        "s15": "Auf iPhone und iPad läuft die Wiedergabe nach Minimieren im Miniplayer über den Tabs weiter. Titel oder Video antippen öffnet den Player. Pause und Wiedergabe stoppen sind getrennt. Der große Player bietet Ton, Untertitel, Aufnehmen, Wiedergabeziel, AirPlay und Vollbild. Tasten: A für Ton, S für Untertitel, F für Vollbild, Escape zum Minimieren. Mit VoiceOver startet und pausiert ein Doppeltippen mit zwei Fingern.",
        "s16": "Vollbild blendet die Tasten aus. Tippen, Escape oder die Zurück-Taste der Fernbedienung holt sie zurück.",
        "s18": "Textuntertitel aus dem Stream, etwa Untertitel für Hörgeschädigte und Videotext, erscheinen unter dem Video. Sie werden vorgelesen, wie SRT- und WebVTT-Untertiteldateien, außer Untertitel vorlesen ist in den Einstellungen aus. Bilduntertitel bleiben im Bild und können nicht vorgelesen werden.",
        "s20": "Ein abgebrochener Livestream verbindet sich selbst neu. Der Ton läuft bei gesperrtem Bildschirm weiter. Einstellungen, Wiedergabeprotokoll kopieren kopiert Puffer- und Neuverbindungsdetails seit dem Start für eine Fehlermeldung.",
        "cast": "Wiedergabeziel schickt den Stream an ein Chromecast im selben Netzwerk. AirPlay daneben schickt den Ton an Apple TV, HomePod oder Lautsprecher; das Bild bleibt auf diesem Gerät. Für das Bild auf dem Fernseher nutze Bildschirmsynchronisierung im Kontrollzentrum.",
        "s22": "Gespeichert in der Dateien-App: Auf meinem iPhone (oder iPad), Accessible IPTV, Recordings. Laufende Aufnahmen stehen oben; aktivieren stoppt sie.",
        "s23": "Geplante Aufnahmen laufen 2 Minuten über das Ende. Die Minuten vorher und nachher stehen in den Einstellungen. Die App bleibt im Hintergrund wach, solange sie aufnimmt und wenn eine Aufnahme innerhalb von sechs Stunden beginnt. War die App geschlossen, bittet eine Mitteilung zur Startzeit, sie zu öffnen.",
        "s26": "Einstellungen exportieren speichert Quellen, Zugangsdaten, Favoriten und Optionen in einer Datei. Einstellungen importieren lädt eine solche Datei von diesem Gerät, einem anderen oder der Android-App. Sprache öffnet die Seite dieser App in der Einstellungen-App.",
        "s28": "Die App sucht einmal am Tag nach einer neuen Version. Mehr, Nach Updates suchen prüft sofort. Installieren öffnet AltStore, das sie installiert. AltStore PAL kann diese App nicht installieren. Wenn du nur AltStore PAL oder gar kein AltStore hast, öffnet Installieren die Download-Seite.",
        "carplay": "CarPlay zeigt favorisierte und zuletzt gesehene Live-Sender und spielt ihren Ton. Dafür braucht es einen Build mit Apples CarPlay-Audio-Berechtigung.",
        "tv": "Apple TV hat keine Sprachsuche, keine M3U-Dateien und keine Einstellungsdateien. Das System kann den Speicher der App leeren; Listen und Programm werden dann neu geladen, Aufnahmen können verloren gehen.",
    },
    "fr": {
        "s1": "Ouvrez Réglages, puis Sources. Ajoutez un identifiant Xtream, une URL M3U, un fichier M3U ou un portail Stalker (adresse et MAC). Xtream et Stalker apportent leur propre guide. Une M3U qui nomme son guide l’apporte aussi ; sinon, ajoutez son URL de guide. Un lien de panneau Xtream complet collé comme serveur remplit l’identifiant.",
        "s4": "En dessous : TV en direct, Films, Séries. Puis En ce moment, Recherche dans le guide, Enregistrements, Plus.",
        "s8": "Chaîne précédente, Vus récemment, Aller au numéro de chaîne, Actualiser les sources, Actualiser le guide, Compte, Réglages, Rechercher des mises à jour, Aide.",
        "s3": "Rechercher est en haut. La recherche couvre tous les groupes de la section ; les noms exacts viennent en premier. Voix, à côté, la remplit par la parole. Effacer la vide.",
        "s5": "Les catégories s’ouvrent en premier. Choisissez une catégorie pour voir ses chaînes ; Toutes reste un choix explicite. Sur iPhone et iPad, les onglets sont Parcourir, Guide, Enregistrements et Réglages. Sur iPad, Apple TV et Vision Pro, les catégories sont à gauche. Les deux listes ont des titres. Choisir une catégorie mène à ses chaînes.",
        "s6": "Les touches numériques d’un clavier sautent à ce numéro de chaîne.",
        "s11": "Rotor Actions : lire dans une autre app, favori, détails, guide, enregistrer ou arrêter l’enregistrement, télécharger. Sans VoiceOver : toucher longuement. Sur Apple TV : maintenir Sélectionner.",
        "s15": "Sur iPhone et iPad, Réduire maintient la lecture dans un mini-lecteur au-dessus des onglets. Touchez son titre ou sa vidéo pour l’agrandir. Pause et Arrêter la lecture sont distincts. Le grand lecteur propose Audio, Sous-titres, Enregistrer, Destination de lecture, AirPlay et Plein écran. Touches : A pour l’audio, S pour les sous-titres, F pour le plein écran, Échap pour réduire. Avec VoiceOver, un double toucher à deux doigts lance ou met en pause.",
        "s16": "Le plein écran masque les boutons. Un toucher, Échap ou le bouton Retour de la télécommande les ramène.",
        "s18": "Les sous-titres texte du flux, comme les sous-titres pour sourds et malentendants et le télétexte, s’affichent sous la vidéo. Ils sont lus à voix haute, comme les fichiers de sous-titres SRT et WebVTT, sauf si Lire les sous-titres est désactivé dans Réglages. Les sous-titres en image restent dans l’image et ne peuvent pas être lus.",
        "s20": "Un direct coupé se reconnecte tout seul. Le son continue écran verrouillé. Réglages, Copier le journal de lecture copie les détails de mise en mémoire tampon et de reconnexion depuis le lancement, pour signaler un problème.",
        "cast": "Destination de lecture envoie le flux vers un Chromecast du même réseau. AirPlay, à côté, envoie le son vers un Apple TV, un HomePod ou une enceinte ; l’image reste sur cet appareil. Pour l’image sur le téléviseur, utilisez Recopie de l’écran dans le centre de contrôle.",
        "s22": "Enregistrés dans l’app Fichiers : Sur mon iPhone (ou iPad), Accessible IPTV, Recordings. Les enregistrements en cours sont listés en premier ; activez-en un pour l’arrêter.",
        "s23": "Les enregistrements programmés continuent 2 minutes après la fin. Changez les minutes avant et après dans Réglages. L’app reste active en arrière-plan pendant un enregistrement et quand un enregistrement commence dans les six heures. Si l’app était fermée, une notification à l’heure de début demande de l’ouvrir.",
        "s26": "Exporter les réglages enregistre sources, identifiants, favoris et options dans un fichier. Importer les réglages en charge un depuis cet appareil, un autre ou l’app Android. Langue ouvre la page de cette app dans l’app Réglages.",
        "s28": "L’app cherche une nouvelle version une fois par jour. Plus, Rechercher des mises à jour le fait tout de suite. Installer ouvre AltStore, qui l’installe. AltStore PAL ne peut pas installer cette app. Si vous n’avez qu’AltStore PAL, ou pas d’AltStore, Installer ouvre la page de téléchargement.",
        "carplay": "CarPlay liste les chaînes en direct favorites et récemment regardées et diffuse leur son. Il faut une version signée avec l’autorisation audio CarPlay d’Apple.",
        "tv": "Apple TV n’a ni recherche vocale, ni fichiers M3U, ni fichiers de réglages. Le système peut vider le stockage de l’app ; les listes et le guide se rechargent alors, et des enregistrements peuvent être perdus.",
    },
    "es": {
        "s1": "Abre Ajustes y luego Fuentes. Añade un acceso Xtream, una URL M3U, un archivo M3U o un portal Stalker (dirección y MAC). Xtream y Stalker traen su propia guía. Una M3U que nombra su guía también la trae; si no, añade su URL de guía. Un enlace completo de panel Xtream pegado como servidor rellena el acceso.",
        "s4": "Debajo: TV en directo, Películas, Series. Luego Ahora, Buscar en la guía, Grabaciones, Más.",
        "s8": "Canal anterior, Vistos recientemente, Ir al número de canal, Actualizar fuentes, Actualizar guía, Cuenta, Ajustes, Buscar actualizaciones, Ayuda.",
        "s3": "Buscar está arriba. Busca en todos los grupos de la sección; los nombres exactos van primero. Voz, al lado, lo rellena hablando. Borrar lo vacía.",
        "s5": "Primero aparecen las categorías. Elige una para ver sus canales; Todos debe seleccionarse expresamente. En iPhone y iPad hay pestañas Explorar, Guía, Grabaciones y Ajustes. En iPad, Apple TV y Vision Pro, las categorías aparecen a la izquierda. Ambas listas tienen encabezados. Elegir una categoría lleva a sus canales.",
        "s6": "Las teclas numéricas de un teclado saltan a ese número de canal.",
        "s11": "Rotor de acciones: reproducir en otra app, favorito, detalles, guía, grabar o detener la grabación, descargar. Sin VoiceOver: mantén pulsado. En Apple TV: mantén pulsado Seleccionar.",
        "s15": "En iPhone y iPad, Minimizar mantiene la reproducción en un minirreproductor sobre las pestañas. Toca su título o vídeo para ampliarlo. Pausa y Detener reproducción son controles separados. El reproductor ampliado ofrece Audio, Subtítulos, Grabar, Destino de reproducción, AirPlay y Pantalla completa. Teclas: A para audio, S para subtítulos, F para pantalla completa, Escape para minimizar. Con VoiceOver, un doble toque con dos dedos reproduce y pausa.",
        "s16": "La pantalla completa oculta los botones. Un toque, Escape o el botón Atrás del mando los vuelve a mostrar.",
        "s18": "Los subtítulos de texto de la emisión, como los subtítulos para sordos y el teletexto, se muestran bajo el vídeo. Se leen en voz alta, igual que los archivos de subtítulos SRT y WebVTT, salvo que Leer subtítulos esté desactivado en Ajustes. Los subtítulos de imagen se quedan en la imagen y no se pueden leer.",
        "s20": "Un directo que se corta se reconecta solo. El sonido sigue con la pantalla bloqueada. Ajustes, Copiar registro de reproducción copia los detalles de carga y reconexión desde el inicio, para informar de un problema.",
        "cast": "Destino de reproducción envía la emisión a un Chromecast de la misma red. AirPlay, al lado, envía el sonido a un Apple TV, HomePod o altavoz; la imagen se queda en este dispositivo. Para la imagen en el televisor, usa Duplicar pantalla en el centro de control.",
        "s22": "Se guardan en la app Archivos: En mi iPhone (o iPad), Accessible IPTV, Recordings. Las grabaciones en curso salen primero; activa una para detenerla.",
        "s23": "Las grabaciones programadas siguen 2 minutos tras el final. Cambia los minutos antes y después en Ajustes. La app sigue activa en segundo plano mientras graba y cuando una grabación empieza en menos de seis horas. Si la app estaba cerrada, una notificación a la hora de inicio pide abrirla.",
        "s26": "Exportar ajustes guarda fuentes, accesos, favoritos y opciones en un archivo. Importar ajustes carga uno desde este dispositivo, otro o la app de Android. Idioma abre la página de esta app en la app Ajustes.",
        "s28": "La app busca una versión nueva una vez al día. Más, Buscar actualizaciones lo hace ahora. Instalar abre AltStore, que la instala. AltStore PAL no puede instalar esta app. Si solo tienes AltStore PAL, o no tienes AltStore, Instalar abre la página de descarga.",
        "carplay": "CarPlay muestra los canales en directo favoritos y vistos hace poco y reproduce su sonido. Necesita una versión firmada con el permiso de audio de CarPlay de Apple.",
        "tv": "Apple TV no tiene búsqueda por voz, archivos M3U ni archivos de ajustes. El sistema puede vaciar el almacenamiento de la app; entonces las listas y la guía se descargan de nuevo y las grabaciones pueden perderse.",
    },
    "it": {
        "s1": "Apri Impostazioni, poi Sorgenti. Aggiungi un accesso Xtream, un URL M3U, un file M3U o un portale Stalker (indirizzo e MAC). Xtream e Stalker portano la loro guida. Una M3U che indica la sua guida la porta con sé; altrimenti aggiungi il suo URL della guida. Un link completo del pannello Xtream incollato come server compila l’accesso.",
        "s4": "Sotto: TV in diretta, Film, Serie. Poi In onda, Cerca nella guida, Registrazioni, Altro.",
        "s8": "Canale precedente, Visti di recente, Vai al numero di canale, Aggiorna sorgenti, Aggiorna guida, Account, Impostazioni, Cerca aggiornamenti, Aiuto.",
        "s3": "Cerca è in alto. Cerca in tutti i gruppi della sezione; i nomi esatti vengono prima. Voce, accanto, la compila parlando. Cancella la svuota.",
        "s5": "Si aprono prima le categorie. Scegline una per vedere i canali; Tutti va scelto esplicitamente. Su iPhone e iPad ci sono le schede Sfoglia, Guida, Registrazioni e Impostazioni. Su iPad, Apple TV e Vision Pro le categorie sono a sinistra. Entrambi gli elenchi hanno intestazioni. Scegliere una categoria porta ai suoi canali.",
        "s6": "I tasti numerici di una tastiera saltano a quel numero di canale.",
        "s11": "Rotore Azioni: riproduci in un’altra app, preferito, dettagli, guida, registra o ferma registrazione, scarica. Senza VoiceOver: tocca e tieni premuto. Su Apple TV: tieni premuto Seleziona.",
        "s15": "Su iPhone e iPad, Riduci mantiene la riproduzione nel mini lettore sopra le schede. Tocca titolo o video per espanderlo. Pausa e Interrompi riproduzione sono separati. Il lettore espanso offre Audio, Sottotitoli, Registra, Destinazione di riproduzione, AirPlay e Schermo intero. Tasti: A per audio, S per sottotitoli, F per schermo intero, Escape per ridurre. Con VoiceOver, un doppio tocco con due dita riproduce e mette in pausa.",
        "s16": "Lo schermo intero nasconde i pulsanti. Un tocco, Esc o il tasto Indietro del telecomando li riporta.",
        "s18": "I sottotitoli di testo del flusso, come i sottotitoli per non udenti e il televideo, compaiono sotto il video. Vengono letti, come i file di sottotitoli SRT e WebVTT, salvo che Leggi i sottotitoli sia disattivato in Impostazioni. I sottotitoli a immagine restano nell’immagine e non possono essere letti.",
        "s20": "Una diretta interrotta si ricollega da sola. L’audio continua a schermo bloccato. Impostazioni, Copia registro di riproduzione copia i dettagli di buffering e riconnessione dall’avvio, per segnalare un problema.",
        "cast": "Destinazione di riproduzione invia il flusso a un Chromecast nella stessa rete. AirPlay, accanto, invia l’audio a un Apple TV, HomePod o altoparlante; l’immagine resta su questo dispositivo. Per l’immagine sul televisore, usa Duplica schermo nel centro di controllo.",
        "s22": "Salvate nell’app File: Sul mio iPhone (o iPad), Accessible IPTV, Recordings. Le registrazioni in corso sono elencate per prime; attivane una per fermarla.",
        "s23": "Le registrazioni programmate durano 2 minuti oltre la fine. Cambia i minuti prima e dopo in Impostazioni. L’app resta attiva in background mentre registra e quando una registrazione inizia entro sei ore. Se l’app era chiusa, una notifica all’ora d’inizio chiede di aprirla.",
        "s26": "Esporta impostazioni salva sorgenti, accessi, preferiti e opzioni in un file. Importa impostazioni ne carica uno da questo dispositivo, da un altro o dall’app Android. Lingua apre la pagina di questa app nell’app Impostazioni.",
        "s28": "L’app cerca una nuova versione una volta al giorno. Altro, Cerca aggiornamenti controlla subito. Installa apre AltStore, che la installa. AltStore PAL non può installare questa app. Se hai solo AltStore PAL, o non hai AltStore, Installa apre la pagina di download.",
        "carplay": "CarPlay elenca i canali in diretta preferiti e visti di recente e ne riproduce l’audio. Serve una build firmata con l’autorizzazione audio CarPlay di Apple.",
        "tv": "Apple TV non ha ricerca vocale, file M3U né file di impostazioni. Il sistema può svuotare la memoria dell’app; liste e guida si scaricano di nuovo e le registrazioni possono andare perse.",
    },
    "pt-BR": {
        "s1": "Abra Ajustes e depois Fontes. Adicione um login Xtream, uma URL M3U, um arquivo M3U ou um portal Stalker (endereço e MAC). Xtream e Stalker trazem o próprio guia. Uma M3U que informa o guia dele também o traz; caso contrário, adicione a URL do guia. Um link de painel Xtream inteiro colado como servidor preenche o login.",
        "s4": "Abaixo: TV ao vivo, Filmes, Séries. Depois No ar, Pesquisar no guia, Gravações, Mais.",
        "s8": "Canal anterior, Vistos recentemente, Ir para número do canal, Atualizar fontes, Atualizar guia, Conta, Ajustes, Procurar atualizações, Ajuda.",
        "s3": "A Busca fica no topo. Busca em todos os grupos da seção; nomes exatos vêm primeiro. Voz, ao lado, preenche falando. Limpar apaga.",
        "s5": "As categorias aparecem primeiro. Escolha uma para ver os canais; Todos precisa ser escolhido explicitamente. No iPhone e iPad há abas Explorar, Guia, Gravações e Ajustes. No iPad, Apple TV e Vision Pro, as categorias ficam à esquerda. As duas listas têm títulos. Escolher uma categoria leva aos seus canais.",
        "s6": "As teclas numéricas de um teclado pulam para esse número de canal.",
        "s11": "Rotor de ações: reproduzir em outro app, favorito, detalhes, guia, gravar ou parar gravação, baixar. Sem VoiceOver: toque e segure. Na Apple TV: segure Selecionar.",
        "s15": "No iPhone e iPad, Minimizar mantém a reprodução em um miniplayer acima das abas. Toque no título ou vídeo para expandir. Pausar e Parar reprodução são controles separados. O player expandido oferece Áudio, Legendas, Gravar, Destino de reprodução, AirPlay e Tela cheia. Teclas: A para áudio, S para legendas, F para tela cheia, Escape para minimizar. Com VoiceOver, um toque duplo com dois dedos reproduz e pausa.",
        "s16": "A tela cheia esconde os botões. Um toque, Esc ou o botão Voltar do controle traz de volta.",
        "s18": "Legendas em texto do canal, como closed captions e teletexto, aparecem abaixo do vídeo. Elas são lidas em voz alta, como os arquivos de legendas SRT e WebVTT, a menos que Ler legendas esteja desativado em Configurações. Legendas em imagem ficam na imagem e não podem ser lidas.",
        "s20": "Uma transmissão ao vivo que cai se reconecta sozinha. O som continua com a tela bloqueada. Ajustes, Copiar registro de reprodução copia os detalhes de carregamento e reconexão desde a abertura, para relatar um problema.",
        "cast": "Destino de reprodução envia o canal para um Chromecast na mesma rede. O AirPlay, ao lado, envia o som para uma Apple TV, HomePod ou caixa de som; a imagem fica neste aparelho. Para a imagem na TV, use Espelhar tela na Central de Controle.",
        "s22": "Salvas no app Arquivos: No Meu iPhone (ou iPad), Accessible IPTV, Recordings. Gravações em andamento aparecem primeiro; ative uma para pará-la.",
        "s23": "Gravações agendadas continuam 2 minutos após o fim. Mude os minutos antes e depois em Configurações. O app fica ativo em segundo plano enquanto grava e quando uma gravação começa em até seis horas. Se o app estava fechado, uma notificação na hora de início pede para abri-lo.",
        "s26": "Exportar configurações salva fontes, logins, favoritos e opções em um arquivo. Importar configurações carrega um deste aparelho, de outro ou do app Android. Idioma abre a página deste app no app Ajustes.",
        "s28": "O app procura uma nova versão uma vez por dia. Mais, Procurar atualizações verifica agora. Instalar abre o AltStore, que faz a instalação. O AltStore PAL não consegue instalar este app. Se você só tem o AltStore PAL, ou não tem o AltStore, Instalar abre a página de download.",
        "carplay": "O CarPlay lista os canais ao vivo favoritos e vistos recentemente e toca o som deles. Precisa de uma versão assinada com a permissão de áudio do CarPlay da Apple.",
        "tv": "A Apple TV não tem busca por voz, arquivos M3U nem arquivos de configurações. O sistema pode limpar o armazenamento do app; então as listas e o guia baixam de novo e gravações podem se perder.",
    },
    "pl": {
        "s1": "Otwórz Ustawienia, potem Źródła. Dodaj login Xtream, adres M3U, plik M3U lub portal Stalker (adres i MAC). Xtream i Stalker mają własny program. M3U, które podaje swój program, też go ma; w innym wypadku dodaj adres programu. Cały link panelu Xtream wklejony jako serwer uzupełnia login.",
        "s4": "Poniżej: TV na żywo, Filmy, Seriale. Potem Teraz, Szukaj w programie, Nagrania, Więcej.",
        "s8": "Poprzedni kanał, Ostatnio oglądane, Przejdź do numeru kanału, Odśwież źródła, Odśwież program, Konto, Ustawienia, Sprawdź aktualizacje, Pomoc.",
        "s3": "Szukaj jest na górze. Przeszukuje wszystkie grupy w sekcji; dokładne nazwy są pierwsze. Głos obok wypełnia je mową. Wyczyść je opróżnia.",
        "s5": "Najpierw otwierają się kategorie. Wybierz kategorię, aby zobaczyć jej kanały; Wszystkie wymaga osobnego wyboru. Na iPhonie i iPadzie są karty Przeglądaj, Program, Nagrania i Ustawienia. Na iPadzie, Apple TV i Vision Pro kategorie są po lewej. Obie listy mają nagłówki. Wybór kategorii przenosi do jej kanałów.",
        "s6": "Klawisze cyfr na klawiaturze przechodzą do kanału o tym numerze.",
        "s11": "Pokrętło Czynności: odtwórz w innej aplikacji, ulubiony, szczegóły, program, nagraj lub zatrzymaj nagrywanie, pobierz. Bez VoiceOver: dotknij i przytrzymaj. Na Apple TV: przytrzymaj Wybierz.",
        "s15": "Na iPhonie i iPadzie Minimalizuj utrzymuje odtwarzanie w miniodtwarzaczu nad kartami. Stuknij tytuł lub wideo, aby go rozwinąć. Pauza i Zatrzymaj odtwarzanie to osobne przyciski. Rozwinięty odtwarzacz oferuje Dźwięk, Napisy, Nagraj, Miejsce odtwarzania, AirPlay i Pełny ekran. Klawisze: A dźwięk, S napisy, F pełny ekran, Escape minimalizuje. Z VoiceOver dwukrotne stuknięcie dwoma palcami odtwarza i wstrzymuje.",
        "s16": "Pełny ekran ukrywa przyciski. Stuknięcie, Escape lub przycisk Wstecz pilota przywraca je.",
        "s18": "Napisy tekstowe ze strumienia, np. napisy dla niesłyszących i telegazeta, są widoczne pod wideo. Są czytane, tak jak pliki napisów SRT i WebVTT, chyba że Czytaj napisy jest wyłączone w Ustawieniach. Napisy graficzne zostają na obrazie i nie mogą być czytane.",
        "s20": "Przerwany kanał na żywo sam łączy się ponownie. Dźwięk gra dalej przy zablokowanym ekranie. Ustawienia, Kopiuj dziennik odtwarzania kopiuje szczegóły buforowania i ponownych połączeń od uruchomienia, do zgłoszenia problemu.",
        "cast": "Miejsce odtwarzania wysyła strumień do Chromecasta w tej samej sieci. AirPlay obok wysyła dźwięk do Apple TV, HomePoda lub głośnika; obraz zostaje na tym urządzeniu. Aby obraz trafił na telewizor, użyj Dublowania ekranu w centrum sterowania.",
        "s22": "Zapisane w aplikacji Pliki: Na moim iPhonie (lub iPadzie), Accessible IPTV, Recordings. Trwające nagrania są pierwsze na liście; aktywuj jedno, aby je zatrzymać.",
        "s23": "Zaplanowane nagrania trwają 2 minuty po końcu. Minuty przed i po zmienisz w Ustawieniach. Aplikacja działa w tle, gdy nagrywa i gdy nagranie zaczyna się w ciągu sześciu godzin. Jeśli aplikacja była zamknięta, powiadomienie o czasie startu prosi o jej otwarcie.",
        "s26": "Eksportuj ustawienia zapisuje źródła, loginy, ulubione i opcje do pliku. Importuj ustawienia wczytuje taki plik z tego urządzenia, innego lub z aplikacji na Androida. Język otwiera stronę tej aplikacji w Ustawieniach.",
        "s28": "Aplikacja sprawdza nową wersję raz dziennie. Więcej, Sprawdź aktualizacje sprawdza od razu. Zainstaluj otwiera AltStore, który ją instaluje. AltStore PAL nie może zainstalować tej aplikacji. Jeśli masz tylko AltStore PAL albo nie masz AltStore, Zainstaluj otwiera stronę pobierania.",
        "carplay": "CarPlay pokazuje ulubione i ostatnio oglądane kanały na żywo i odtwarza ich dźwięk. Wymaga wersji podpisanej z uprawnieniem audio CarPlay od Apple.",
        "tv": "Apple TV nie ma wyszukiwania głosowego, plików M3U ani plików ustawień. System może wyczyścić pamięć aplikacji; listy i program pobiorą się wtedy ponownie, a nagrania mogą zniknąć.",
    },
    "ru": {
        "s1": "Откройте Настройки, затем Источники. Добавьте логин Xtream, ссылку M3U, файл M3U или портал Stalker (адрес и MAC). Xtream и Stalker приносят свою программу. M3U, в котором указана программа, тоже её приносит; иначе добавьте ссылку на программу. Целая ссылка на панель Xtream, вставленная как сервер, заполняет логин.",
        "s4": "Ниже: Прямой эфир, Фильмы, Сериалы. Затем Сейчас в эфире, Поиск по программе, Записи, Ещё.",
        "s8": "Предыдущий канал, Недавно смотрели, Перейти к номеру канала, Обновить источники, Обновить программу, Аккаунт, Настройки, Проверить обновления, Справка.",
        "s3": "Поиск вверху. Он ищет во всех группах раздела; точные названия первыми. Голос рядом заполняет его речью. Очистить стирает.",
        "s5": "Сначала открываются категории. Выберите категорию для просмотра её каналов; Все нужно выбрать отдельно. На iPhone и iPad доступны вкладки Обзор, Программа, Записи и Настройки. На iPad, Apple TV и Vision Pro категории слева. У обоих списков есть заголовки. Выбор категории переводит к её каналам.",
        "s6": "Цифровые клавиши клавиатуры переходят к каналу с этим номером.",
        "s11": "Ротор действий: открыть в другом приложении, избранное, подробно, программа, записать или остановить запись, скачать. Без VoiceOver: коснитесь и удерживайте. На Apple TV: удерживайте кнопку выбора.",
        "s15": "На iPhone и iPad кнопка Свернуть оставляет воспроизведение в мини-плеере над вкладками. Нажмите название или видео, чтобы развернуть. Пауза и Остановить воспроизведение — отдельные кнопки. В развёрнутом плеере доступны Звук, Субтитры, Запись, Устройство воспроизведения, AirPlay и Полный экран. Клавиши: A звук, S субтитры, F полный экран, Escape свернуть. С VoiceOver двойное касание двумя пальцами запускает и приостанавливает воспроизведение.",
        "s16": "Полный экран скрывает кнопки. Касание, Escape или кнопка «Назад» на пульте возвращает их.",
        "s18": "Текстовые субтитры потока, например скрытые субтитры и телетекст, показываются под видео. Они озвучиваются, как и файлы субтитров SRT и WebVTT, если в Настройках не выключено «Озвучивать субтитры». Графические субтитры остаются на изображении и не озвучиваются.",
        "s20": "Прервавшийся эфир переподключается сам. Звук продолжает играть при заблокированном экране. Настройки, Копировать журнал воспроизведения копирует сведения о буферизации и переподключениях с момента запуска для сообщения о проблеме.",
        "cast": "Устройство воспроизведения отправляет поток на Chromecast в той же сети. AirPlay рядом отправляет звук на Apple TV, HomePod или колонку; изображение остаётся на этом устройстве. Чтобы вывести изображение на телевизор, используйте «Повтор экрана» в Пункте управления.",
        "s22": "Сохраняются в приложении «Файлы»: На iPhone (или iPad), Accessible IPTV, Recordings. Идущие записи стоят первыми; активируйте запись, чтобы остановить её.",
        "s23": "Запланированные записи идут 2 минуты после конца. Минуты до и после меняются в Настройках. Приложение работает в фоне, пока пишет, и когда запись начнётся в ближайшие шесть часов. Если приложение было закрыто, уведомление в момент начала попросит открыть его.",
        "s26": "Экспорт настроек сохраняет источники, логины, избранное и параметры в файл. Импорт настроек загружает такой файл с этого устройства, другого или из приложения для Android. Язык открывает страницу этого приложения в Настройках.",
        "s28": "Приложение раз в день проверяет новую версию. Ещё, Проверить обновления проверяет сразу. Установить открывает AltStore, который её установит. AltStore PAL не может установить это приложение. Если есть только AltStore PAL или AltStore нет совсем, Установить открывает страницу загрузки.",
        "carplay": "CarPlay показывает избранные и недавно просмотренные каналы и воспроизводит их звук. Нужна сборка, подписанная с разрешением Apple на аудио в CarPlay.",
        "tv": "На Apple TV нет голосового поиска, файлов M3U и файлов настроек. Система может очистить хранилище приложения; тогда плейлисты и программа загрузятся заново, а записи могут пропасть.",
    },
    "tr": {
        "s1": "Ayarlar’ı, sonra Kaynaklar’ı açın. Bir Xtream girişi, M3U adresi, M3U dosyası veya Stalker portalı (adres ve MAC) ekleyin. Xtream ve Stalker kendi rehberini getirir. Rehberini belirten bir M3U da onu getirir; yoksa rehber adresini ekleyin. Sunucu olarak yapıştırılan tam Xtream panel bağlantısı girişi doldurur.",
        "s4": "Altında: Canlı TV, Filmler, Diziler. Sonra Şimdi yayında, Rehberde ara, Kayıtlar, Diğer.",
        "s8": "Önceki kanal, Son izlenenler, Kanal numarasına git, Kaynakları yenile, Rehberi yenile, Hesap, Ayarlar, Güncellemeleri denetle, Yardım.",
        "s3": "Arama en üstte. Bölümdeki tüm gruplarda arar; tam eşleşen adlar önce gelir. Yanındaki Ses, konuşarak doldurur. Temizle boşaltır.",
        "s5": "Önce kategoriler açılır. Kanalları görmek için kategori seçin; Tümü ayrıca seçilmelidir. iPhone ve iPad’de Göz at, Rehber, Kayıtlar ve Ayarlar sekmeleri vardır. iPad, Apple TV ve Vision Pro’da kategoriler soldadır. Her iki listenin başlığı vardır. Kategori seçmek kanallarına götürür.",
        "s6": "Klavyedeki rakam tuşları o kanal numarasına atlar.",
        "s11": "Eylemler rotoru: başka uygulamada oynat, favori, ayrıntılar, rehber, kaydet veya kaydı durdur, indir. VoiceOver olmadan: dokunup basılı tutun. Apple TV’de: Seç’i basılı tutun.",
        "s15": "iPhone ve iPad’de Küçült, oynatmayı sekmelerin üzerindeki mini oynatıcıda sürdürür. Genişletmek için başlığa veya videoya dokunun. Duraklat ve Oynatmayı durdur ayrı denetimlerdir. Büyük oynatıcıda Ses, Altyazılar, Kaydet, Oynatma hedefi, AirPlay ve Tam ekran bulunur. Tuşlar: ses için A, altyazı için S, tam ekran için F, küçültmek için Escape. VoiceOver ile iki parmakla çift dokunma oynatır ve duraklatır.",
        "s16": "Tam ekran düğmeleri gizler. Dokunma, Escape veya kumandanın Geri düğmesi onları geri getirir.",
        "s18": "Yayındaki metin altyazılar, örneğin işitme engelliler için altyazı ve teletekst, videonun altında gösterilir. SRT ve WebVTT altyazı dosyaları gibi seslendirilirler, Ayarlar’da Altyazıları seslendir kapalı değilse. Görüntü altyazılar görüntüde kalır ve seslendirilemez.",
        "s20": "Kopan canlı yayın kendiliğinden yeniden bağlanır. Ekran kilitliyken ses çalmaya devam eder. Ayarlar, Oynatma günlüğünü kopyala, açılıştan beri arabelleğe alma ve yeniden bağlanma ayrıntılarını bir sorun bildirimi için kopyalar.",
        "cast": "Oynatma hedefi akışı aynı ağdaki bir Chromecast’e gönderir. Yanındaki AirPlay sesi Apple TV, HomePod veya hoparlöre gönderir; görüntü bu cihazda kalır. Görüntüyü televizyona vermek için Denetim Merkezi’ndeki Ekran Yansıtma’yı kullanın.",
        "s22": "Dosyalar uygulamasında kaydedilir: iPhone’umda (veya iPad’imde), Accessible IPTV, Recordings. Süren kayıtlar en üstte listelenir; durdurmak için birini etkinleştirin.",
        "s23": "Zamanlanmış kayıtlar bitişten sonra 2 dakika sürer. Önceki ve sonraki dakikaları Ayarlar’da değiştirin. Uygulama kayıt yaparken ve altı saat içinde başlayacak bir kayıt varken arka planda açık kalır. Uygulama kapalıysa, başlangıç saatinde bir bildirim onu açmanızı ister.",
        "s26": "Ayarları dışa aktar; kaynakları, girişleri, favorileri ve seçenekleri bir dosyaya kaydeder. Ayarları içe aktar, böyle bir dosyayı bu cihazdan, başka bir cihazdan veya Android uygulamasından yükler. Dil, Ayarlar uygulamasında bu uygulamanın sayfasını açar.",
        "s28": "Uygulama günde bir kez yeni sürüm arar. Diğer, Güncellemeleri denetle hemen denetler. Yükle, onu yükleyen AltStore’u açar. AltStore PAL bu uygulamayı yükleyemez. Yalnızca AltStore PAL varsa veya AltStore yoksa Yükle, indirme sayfasını açar.",
        "carplay": "CarPlay favori ve son izlenen canlı kanalları listeler ve seslerini çalar. Apple’ın CarPlay ses izniyle imzalanmış bir sürüm gerekir.",
        "tv": "Apple TV’de sesli arama, M3U dosyası ve ayar dosyası yoktur. Sistem uygulamanın depolamasını temizleyebilir; o zaman listeler ve rehber yeniden indirilir, kayıtlar kaybolabilir.",
    },
    "hu": {
        "s1": "Nyissa meg a Beállításokat, majd a Forrásokat. Adjon hozzá Xtream belépést, M3U URL-t, M3U fájlt vagy Stalker portált (cím és MAC). Az Xtream és a Stalker saját műsorújságot hoz. Az M3U, amely megnevezi a műsorújságját, szintén hozza; egyébként adja meg a műsorújság URL-jét. A kiszolgáló mezőbe illesztett teljes Xtream panelhivatkozás kitölti a belépést.",
        "s4": "Alatta: Élő TV, Filmek, Sorozatok. Majd Most műsoron, Keresés a műsorújságban, Rögzítések, Továbbiak.",
        "s8": "Előző csatorna, Legutóbb nézett, Ugrás csatornaszámra, Források frissítése, Műsorújság frissítése, Fiók, Beállítások, Frissítések keresése, Súgó.",
        "s3": "A Keresés felül van. A szakasz összes csoportjában keres; a pontos nevek elöl vannak. A mellette lévő Hang beszéddel tölti ki. A Törlés kiüríti.",
        "s5": "Először a kategóriák jelennek meg. Válasszon kategóriát a csatornáihoz; az Összes külön választás. iPhone-on és iPaden a lapfülek: Böngészés, Műsorújság, Rögzítések és Beállítások. iPaden, Apple TV-n és Vision Prón a kategóriák bal oldalon vannak. Mindkét listának van címsora. A kategória kiválasztása a csatornáihoz vezet.",
        "s6": "A billentyűzet számgombjai az adott csatornaszámra ugranak.",
        "s11": "Műveletek rotor: lejátszás másik alkalmazásban, kedvenc, részletek, műsorújság, rögzítés vagy rögzítés leállítása, letöltés. VoiceOver nélkül: érintse meg és tartsa. Apple TV-n: tartsa lenyomva a Kiválasztás gombot.",
        "s15": "iPhone-on és iPaden a Kis méret gomb után a lejátszás a lapfülek feletti minilejátszóban folytatódik. A címre vagy videóra koppintva újra megnyitható. A szüneteltetés és a lejátszás leállítása külön vezérlő. A nagy lejátszóban hang, felirat, rögzítés, lejátszási cél, AirPlay és teljes képernyő érhető el. Billentyűk: A hangsáv, S felirat, F teljes képernyő, Escape kis méret. VoiceOverrel a kétujjas dupla koppintás indít és szüneteltet.",
        "s16": "A teljes képernyő elrejti a gombokat. Koppintás, Escape vagy a távirányító Vissza gombja visszahozza őket.",
        "s18": "Az adás szöveges feliratai, például a hallássérülteknek szóló felirat és a teletext, a videó alatt jelennek meg. A program felolvassa őket, az SRT és WebVTT feliratfájlokhoz hasonlóan, kivéve ha a Feliratok felolvasása ki van kapcsolva a Beállításokban. A képes feliratok a képen maradnak, és nem olvashatók fel.",
        "s20": "A megszakadt élő adás magától újrakapcsolódik. Lezárt képernyőnél a hang tovább szól. Beállítások, Lejátszási napló másolása: az indítás óta történt pufferelési és újrakapcsolódási adatokat másolja egy hibajelentéshez.",
        "cast": "A lejátszási cél az adást egy ugyanazon a hálózaton lévő Chromecastra küldi. A mellette lévő AirPlay a hangot küldi Apple TV-re, HomePodra vagy hangszóróra; a kép ezen az eszközön marad. A kép televízióra viteléhez használja a Vezérlőközpont Képtükrözését.",
        "s22": "Mentés helye a Fájlok alkalmazásban: Saját iPhone (vagy iPad), Accessible IPTV, Recordings. A folyamatban lévő rögzítések elöl vannak; aktiváljon egyet a leállításához.",
        "s23": "Az ütemezett rögzítések a vége után még 2 percig futnak. Az előtte és utána perceket a Beállításokban módosíthatja. Az alkalmazás ébren marad a háttérben, amíg rögzít, és ha egy rögzítés hat órán belül indul. Ha az alkalmazás be volt zárva, a kezdéskor egy értesítés kéri, hogy nyissa meg.",
        "s26": "A Beállítások exportálása fájlba menti a forrásokat, fiókokat, kedvenceket és beállításokat. A Beállítások importálása betölt egy ilyen fájlt erről az eszközről, egy másikról vagy az Android-alkalmazásból. A Nyelv megnyitja ennek az alkalmazásnak az oldalát a Beállítások alkalmazásban.",
        "s28": "Az alkalmazás naponta egyszer keres új verziót. A Továbbiak, Frissítések keresése azonnal ellenőriz. A Telepítés megnyitja az AltStore-t, amely telepíti. Az AltStore PAL nem tudja telepíteni ezt az alkalmazást. Ha csak AltStore PAL van, vagy nincs AltStore, a Telepítés a letöltési oldalt nyitja meg.",
        "carplay": "A CarPlay felsorolja a kedvenc és a legutóbb nézett élő csatornákat, és lejátssza a hangjukat. Ehhez az Apple CarPlay-hangjogosultságával aláírt build kell.",
        "tv": "Az Apple TV-n nincs hangalapú keresés, M3U fájl és beállításfájl. A rendszer törölheti az alkalmazás tárhelyét; ekkor a listák és a műsorújság újra letöltődnek, a rögzítések elveszhetnek.",
    },
    "ja": {
        "s1": "設定、次にソースを開きます。Xtream のログイン、M3U の URL、M3U ファイル、または Stalker ポータル（アドレスと MAC）を追加します。Xtream と Stalker は番組表を一緒に取り込みます。番組表を指定した M3U も同様です。指定がなければ番組表の URL を追加してください。サーバー欄に Xtream のパネルリンクを丸ごと貼り付けると、ログインが自動で入ります。",
        "s4": "その下にライブTV、映画、シリーズ。次に放送中、番組表を検索、録画、その他。",
        "s8": "前のチャンネル、最近見たもの、チャンネル番号へ移動、ソースを更新、番組表を更新、アカウント、設定、アップデートを確認、ヘルプ。",
        "s3": "検索は一番上です。セクション内のすべてのグループを検索し、完全に一致する名前が先に出ます。隣の音声で話して入力できます。クリアで消えます。",
        "s5": "最初にカテゴリが開きます。カテゴリを選ぶと、そのチャンネルが表示されます。すべて表示する場合は「すべて」を選びます。iPhoneとiPadにはブラウズ、番組表、録画、設定のタブがあります。iPad、Apple TV、Vision Proではカテゴリは左側です。両方のリストに見出しがあります。カテゴリを選ぶとチャンネルに移動します。",
        "s6": "キーボードの数字キーでそのチャンネル番号に移動します。",
        "s11": "アクションローター: 他のアプリで再生、お気に入り、詳細、番組表、録画または録画停止、ダウンロード。VoiceOver なしでは長押し。Apple TV では選択ボタンを長押し。",
        "s15": "iPhoneとiPadでは「最小化」でタブの上のミニプレーヤーに再生を続けられます。タイトルや映像をタップすると開きます。一時停止と再生停止は別の操作です。開いたプレーヤーには音声、字幕、録画、再生先、AirPlay、全画面があります。キーは音声がA、字幕がS、全画面がF、最小化がEscapeです。VoiceOverでは2本指のダブルタップで再生と一時停止を切り替えます。",
        "s16": "全画面ではボタンが隠れます。タップ、Escape、またはリモコンの戻るボタンで戻ります。",
        "s18": "ストリームの文字字幕 (クローズドキャプションや文字多重放送など) は映像の下に表示され、SRT や WebVTT の字幕ファイルと同じく読み上げられます (設定の字幕を読み上げるがオフの場合を除く)。画像の字幕は映像の中に残り、読み上げられません。",
        "s20": "途切れたライブ配信は自動で再接続します。画面をロックしても音声は流れ続けます。設定の「再生ログをコピー」は、起動以降のバッファリングと再接続の詳細を問題報告用にコピーします。",
        "cast": "再生先は、同じネットワーク上の Chromecast にストリームを送ります。隣の AirPlay は音声を Apple TV、HomePod、スピーカーへ送ります。映像はこのデバイスに残ります。映像をテレビに出すには、コントロールセンターの画面ミラーリングを使ってください。",
        "s22": "ファイル App に保存されます: このiPhone内 (または iPad)、Accessible IPTV、Recordings。録画中のものが先頭に並び、実行すると停止します。",
        "s23": "予約録画は終了後 2 分まで続きます。前後の分数は設定で変えられます。録画中と、6 時間以内に録画が始まるとき、アプリはバックグラウンドで動き続けます。アプリが閉じられていた場合は、開始時刻に通知でアプリを開くよう求めます。",
        "s26": "設定をエクスポートは、ソース、ログイン、お気に入り、オプションをファイルに保存します。設定をインポートは、この機器、別の機器、または Android アプリのファイルを読み込みます。言語は設定 App のこのアプリのページを開きます。",
        "s28": "アプリは 1 日 1 回新しいバージョンを確認します。その他、アップデートを確認ですぐに確認します。インストールで AltStore が開き、インストールします。AltStore PAL ではこのアプリをインストールできません。AltStore PAL しかない場合や AltStore がない場合は、インストールでダウンロードページが開きます。",
        "carplay": "CarPlay にはお気に入りと最近見たライブチャンネルが並び、音声を再生します。Apple の CarPlay オーディオ権限で署名されたビルドが必要です。",
        "tv": "Apple TV には音声検索、M3U ファイル、設定ファイルがありません。システムがアプリの保存領域を消すことがあり、その場合プレイリストと番組表は再ダウンロードされ、録画は失われることがあります。",
    },
    "zh-Hans": {
        "s1": "打开设置，然后打开播放源。添加 Xtream 登录信息、M3U 网址、M3U 文件或 Stalker 门户（地址和 MAC）。Xtream 和 Stalker 自带节目指南。如果 M3U 中写明了指南，也会一并带入；否则请添加其指南网址。把完整的 Xtream 面板链接粘贴到服务器栏即可自动填写登录信息。",
        "s4": "下方是直播电视、电影、剧集。接着是正在播出、搜索节目单、录制、更多。",
        "s8": "上一个频道、最近观看、转到频道号、刷新播放源、刷新节目单、账户、设置、检查更新、帮助。",
        "s3": "搜索在顶部。它搜索本分区的所有分组；完全匹配的名称排在前面。旁边的语音可通过说话填写。清除会清空它。",
        "s5": "首先显示分类。选择分类查看其中的频道；查看全部需要单独选择。iPhone 和 iPad 提供浏览、节目指南、录制和设置标签页。iPad、Apple TV 和 Vision Pro 的分类位于左侧。两个列表都有标题。选择分类后移至其频道。",
        "s6": "键盘上的数字键会跳到对应编号的频道。",
        "s11": "操作转子：用其他应用播放、收藏、详情、节目单、录制或停止录制、下载。不用 VoiceOver 时：按住。在 Apple TV 上：按住选择键。",
        "s15": "在 iPhone 和 iPad 上，最小化会在标签页上方的迷你播放器中继续播放。轻点标题或视频可展开。暂停和停止播放是独立控件。展开的播放器提供音频、字幕、录制、播放目标、AirPlay 和全屏。快捷键：A 选择音频，S 选择字幕，F 全屏，Escape 最小化。使用 VoiceOver 时，双指轻点两次可播放或暂停。",
        "s16": "全屏会隐藏按钮。轻点、Escape 或遥控器的返回键可让它们回来。",
        "s18": "流中的文字字幕（如隐藏式字幕和图文电视）显示在视频下方，并会像 SRT 和 WebVTT 字幕文件一样朗读，除非设置中关闭了朗读字幕。图像字幕留在画面里，无法朗读。",
        "s20": "中断的直播会自动重新连接。锁屏后声音继续播放。设置中的“复制播放日志”会复制启动以来的缓冲和重新连接详情，用于报告问题。",
        "cast": "播放目标会把流发送到同一网络中的 Chromecast。旁边的 AirPlay 会把声音发送到 Apple TV、HomePod 或扬声器，画面仍留在本设备上。若要把画面送到电视，请使用控制中心的屏幕镜像。",
        "s22": "保存在“文件”App：我的 iPhone（或 iPad）、Accessible IPTV、Recordings。正在录制的排在最前；激活一项即可停止。",
        "s23": "预约录制会在结束后继续 2 分钟。可在设置中更改提前和延后的分钟数。录制期间，以及六小时内有录制开始时，应用会在后台保持运行。如果应用已关闭，开始时间会有通知提醒你打开它。",
        "s26": "导出设置会把播放源、登录信息、收藏和选项保存到文件。导入设置可从本设备、其他设备或 Android 应用载入此文件。语言会在“设置”App 中打开本应用的页面。",
        "s28": "应用每天检查一次新版本。更多、检查更新会立即检查。安装会打开 AltStore 进行安装。AltStore PAL 无法安装此应用。如果只有 AltStore PAL 或没有 AltStore，安装会打开下载页面。",
        "carplay": "CarPlay 列出收藏和最近观看的直播频道并播放声音。需要使用带有 Apple CarPlay 音频权限签名的版本。",
        "tv": "Apple TV 没有语音搜索、M3U 文件和设置文件。系统可能清除应用的存储；之后播放列表和节目单会重新下载，录制可能丢失。",
    },
    "ar": {
        "s1": "افتح الإعدادات ثم المصادر. أضف بيانات دخول Xtream أو رابط M3U أو ملف M3U أو بوابة Stalker (العنوان وMAC). يجلب Xtream وStalker دليلهما. وملف M3U الذي يذكر دليله يجلبه أيضًا؛ وإلا أضف رابط الدليل. لصق رابط لوحة Xtream كاملًا في حقل الخادم يملأ بيانات الدخول.",
        "s4": "بالأسفل: تلفاز مباشر، أفلام، مسلسلات. ثم يُعرض الآن، البحث في الدليل، التسجيلات، المزيد.",
        "s8": "القناة السابقة، شوهد مؤخرًا، الانتقال إلى رقم قناة، تحديث المصادر، تحديث الدليل، الحساب، الإعدادات، التحقق من التحديثات، المساعدة.",
        "s3": "البحث في الأعلى. يبحث في كل مجموعات القسم؛ الأسماء المطابقة تمامًا أولًا. زر صوت بجانبه يملؤه بالكلام. مسح يفرغه.",
        "s5": "تفتح الفئات أولًا. اختر فئة لعرض قنواتها؛ عرض الكل يحتاج إلى اختيار صريح. على iPhone وiPad توجد علامات تبويب تصفح والدليل والتسجيلات والإعدادات. على iPad وApple TV وVision Pro تظهر الفئات على اليسار. لكلتا القائمتين عناوين. اختيار فئة ينقلك إلى قنواتها.",
        "s6": "مفاتيح الأرقام في لوحة المفاتيح تنتقل إلى رقم القناة.",
        "s11": "دوار الإجراءات: تشغيل في تطبيق آخر، المفضلة، التفاصيل، الدليل، تسجيل أو إيقاف التسجيل، تنزيل. بدون VoiceOver: المس مع الاستمرار. على Apple TV: اضغط مطولًا على زر التحديد.",
        "s15": "على iPhone وiPad يبقي تصغير التشغيل مستمرًا في مشغل مصغر فوق علامات التبويب. اضغط العنوان أو الفيديو لتوسيعه. الإيقاف المؤقت وإيقاف التشغيل عنصران منفصلان. يقدم المشغل الموسع الصوت والترجمة والتسجيل ووجهة التشغيل وAirPlay وملء الشاشة. المفاتيح: A للصوت وS للترجمة وF لملء الشاشة وEscape للتصغير. مع VoiceOver، النقر المزدوج بإصبعين يشغّل ويوقف مؤقتًا.",
        "s16": "ملء الشاشة يخفي الأزرار. نقرة أو Escape أو زر الرجوع في جهاز التحكم يعيدها.",
        "s18": "ترجمة البث النصية، مثل الترجمة المغلقة والنص المتلفز، تظهر تحت الفيديو. وتُقرأ بصوت عالٍ مثل ملفات الترجمة SRT وWebVTT، ما لم تكن قراءة الترجمة متوقفة في الإعدادات. ترجمة الصور تبقى في الصورة ولا يمكن قراءتها.",
        "s20": "البث المباشر الذي ينقطع يعيد الاتصال تلقائيًا. يستمر الصوت والشاشة مقفلة. الإعدادات، نسخ سجل التشغيل ينسخ تفاصيل التخزين المؤقت وإعادة الاتصال منذ التشغيل، لإرفاقها ببلاغ عن مشكلة.",
        "cast": "وجهة التشغيل ترسل البث إلى جهاز Chromecast على الشبكة نفسها. وAirPlay بجانبه يرسل الصوت إلى Apple TV أو HomePod أو مكبر صوت؛ وتبقى الصورة على هذا الجهاز. لإظهار الصورة على التلفاز استخدم تكرار الشاشة من مركز التحكم.",
        "s22": "تُحفظ في تطبيق الملفات: على iPhone (أو iPad)، Accessible IPTV، Recordings. التسجيلات الجارية تظهر أولًا؛ فعّل أحدها لإيقافه.",
        "s23": "التسجيلات المجدولة تستمر دقيقتين بعد النهاية. غيّر دقائق ما قبل وما بعد في الإعدادات. يبقى التطبيق يعمل في الخلفية أثناء التسجيل وعندما يبدأ تسجيل خلال ست ساعات. إن كان التطبيق مغلقًا، يطلب إشعار عند وقت البدء فتحه.",
        "s26": "تصدير الإعدادات يحفظ المصادر وبيانات الدخول والمفضلة والخيارات في ملف. استيراد الإعدادات يحمّل ملفًا من هذا الجهاز أو جهاز آخر أو من تطبيق Android. اللغة تفتح صفحة هذا التطبيق في تطبيق الإعدادات.",
        "s28": "يبحث التطبيق عن إصدار جديد مرة يوميًا. المزيد، التحقق من التحديثات يتحقق الآن. تثبيت يفتح AltStore الذي يثبّته. لا يستطيع AltStore PAL تثبيت هذا التطبيق. إذا كان لديك AltStore PAL فقط، أو لم يكن لديك AltStore، يفتح تثبيت صفحة التنزيل.",
        "carplay": "يعرض CarPlay القنوات المباشرة المفضلة والتي شوهدت مؤخرًا ويشغّل صوتها. يحتاج إلى نسخة موقّعة بإذن صوت CarPlay من Apple.",
        "tv": "لا يوجد في Apple TV بحث صوتي ولا ملفات M3U ولا ملفات إعدادات. قد يمسح النظام تخزين التطبيق؛ عندها تُنزَّل القوائم والدليل من جديد وقد تضيع التسجيلات.",
    },
    "hi": {
        "s1": "सेटिंग्स, फिर स्रोत खोलें। Xtream लॉगिन, M3U URL, M3U फ़ाइल या Stalker पोर्टल (पता और MAC) जोड़ें। Xtream और Stalker अपनी गाइड साथ लाते हैं। जो M3U अपनी गाइड बताता है वह भी लाता है; वरना उसका गाइड URL जोड़ें। सर्वर में पूरा Xtream पैनल लिंक चिपकाने पर लॉगिन भर जाता है।",
        "s4": "नीचे: लाइव टीवी, फ़िल्में, सीरीज़। फिर अभी प्रसारित, गाइड में खोजें, रिकॉर्डिंग, और।",
        "s8": "पिछला चैनल, हाल में देखे गए, चैनल नंबर पर जाएँ, स्रोत रीफ़्रेश करें, गाइड रीफ़्रेश करें, खाता, सेटिंग्स, अपडेट जाँचें, सहायता।",
        "s3": "खोज सबसे ऊपर है। यह सेक्शन के सभी समूहों में खोजती है; सटीक नाम पहले आते हैं। बगल का आवाज़ बटन बोलकर भरता है। साफ़ करें इसे खाली करता है।",
        "s5": "पहले श्रेणियाँ खुलती हैं। चैनल देखने के लिए श्रेणी चुनें; सभी चैनल देखने के लिए सभी अलग से चुनना होगा। iPhone और iPad में ब्राउज़ करें, गाइड, रिकॉर्डिंग और सेटिंग्स टैब हैं। iPad, Apple TV और Vision Pro पर श्रेणियाँ बाईं ओर हैं। दोनों सूचियों में शीर्षक हैं। श्रेणी चुनने पर उसके चैनल खुलते हैं।",
        "s6": "कीबोर्ड की संख्या कुंजियाँ उस चैनल नंबर पर ले जाती हैं।",
        "s11": "क्रियाएँ रोटर: दूसरे ऐप में चलाएँ, पसंदीदा, विवरण, गाइड, रिकॉर्ड करें या रिकॉर्डिंग रोकें, डाउनलोड। VoiceOver के बिना: छूकर दबाए रखें। Apple TV पर: चुनें बटन दबाए रखें।",
        "s15": "iPhone और iPad पर छोटा करें से टैब के ऊपर मिनी प्लेयर में चलना जारी रहता है। बड़ा करने के लिए उसके शीर्षक या वीडियो पर टैप करें। रोकें और चलाना बंद करें अलग नियंत्रण हैं। बड़े प्लेयर में ऑडियो, उपशीर्षक, रिकॉर्ड, प्लेबैक गंतव्य, AirPlay और पूर्ण स्क्रीन हैं। कुंजियाँ: ऑडियो के लिए A, उपशीर्षक के लिए S, पूर्ण स्क्रीन के लिए F, छोटा करने के लिए Escape। VoiceOver के साथ दो उँगलियों से दो बार टैप चलाता और रोकता है।",
        "s16": "पूर्ण स्क्रीन बटन छिपा देती है। टैप, Escape या रिमोट का वापस बटन उन्हें लौटाता है।",
        "s18": "स्ट्रीम के टेक्स्ट उपशीर्षक, जैसे क्लोज़्ड कैप्शन और टेलीटेक्स्ट, वीडियो के नीचे दिखते हैं। SRT और WebVTT उपशीर्षक फ़ाइलों की तरह ये पढ़े भी जाते हैं, जब तक सेटिंग्स में उपशीर्षक पढ़ें बंद न हो। तस्वीर वाले उपशीर्षक तस्वीर में ही रहते हैं और पढ़े नहीं जा सकते।",
        "s20": "टूटी हुई लाइव स्ट्रीम अपने आप फिर जुड़ जाती है। स्क्रीन लॉक होने पर भी आवाज़ चलती रहती है। सेटिंग्स में प्लेबैक लॉग कॉपी करें, ऐप खुलने के बाद से बफ़रिंग और दोबारा कनेक्ट होने का ब्योरा कॉपी करता है, ताकि समस्या की रिपोर्ट भेजी जा सके।",
        "cast": "प्लेबैक गंतव्य स्ट्रीम को उसी नेटवर्क के Chromecast पर भेजता है। बगल में AirPlay आवाज़ को Apple TV, HomePod या स्पीकर पर भेजता है; तस्वीर इसी डिवाइस पर रहती है। तस्वीर टीवी पर लाने के लिए कंट्रोल सेंटर में स्क्रीन मिररिंग इस्तेमाल करें।",
        "s22": "Files ऐप में सहेजी जाती हैं: On My iPhone (या iPad), Accessible IPTV, Recordings। चल रही रिकॉर्डिंग पहले दिखती हैं; रोकने के लिए किसी को सक्रिय करें।",
        "s23": "शेड्यूल की गई रिकॉर्डिंग अंत के बाद 2 मिनट चलती हैं। पहले और बाद के मिनट सेटिंग्स में बदलें। रिकॉर्डिंग के दौरान, और जब छह घंटे में कोई रिकॉर्डिंग शुरू होनी हो, ऐप बैकग्राउंड में चालू रहता है। अगर ऐप बंद था, तो शुरू होने के समय एक सूचना ऐप खोलने को कहती है।",
        "s26": "सेटिंग्स निर्यात करें स्रोत, लॉगिन, पसंदीदा और विकल्प एक फ़ाइल में सहेजता है। सेटिंग्स आयात करें ऐसी फ़ाइल इस डिवाइस, किसी दूसरे डिवाइस या Android ऐप से लोड करता है। भाषा Settings ऐप में इस ऐप का पेज खोलता है।",
        "s28": "ऐप दिन में एक बार नया संस्करण जाँचता है। और, अपडेट जाँचें अभी जाँचता है। इंस्टॉल करें AltStore खोलता है, जो इसे इंस्टॉल करता है। AltStore PAL यह ऐप इंस्टॉल नहीं कर सकता। अगर आपके पास केवल AltStore PAL है, या AltStore नहीं है, तो इंस्टॉल करें डाउनलोड पेज खोलता है।",
        "carplay": "CarPlay पसंदीदा और हाल में देखे गए लाइव चैनल दिखाता है और उनकी आवाज़ चलाता है। इसके लिए Apple की CarPlay ऑडियो अनुमति से साइन किया गया बिल्ड चाहिए।",
        "tv": "Apple TV में आवाज़ खोज, M3U फ़ाइलें और सेटिंग्स फ़ाइलें नहीं हैं। सिस्टम ऐप का स्टोरेज साफ़ कर सकता है; तब प्लेलिस्ट और गाइड फिर से डाउनलोड होते हैं, और रिकॉर्डिंग खो सकती हैं।",
    },
}


def main():
    res = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_RES
    for suffix, lang in LANGS.items():
        src = res / (f"raw-{suffix}" if suffix else "raw") / "help.md"
        blocks = re.split(r"\n\s*\n", src.read_text(encoding="utf-8").strip())
        sections = []
        for b in blocks:
            if b.startswith("# "):
                sections.append((b, []))
            elif sections:
                sections[-1][1].append(b)
        if len(sections) != len(SECTIONS):
            sys.exit(f"{src}: {len(sections)} sections, expected {len(SECTIONS)}; update SECTIONS")
        t = IOS[lang]
        out = []
        for si, ((head, paras), rule) in enumerate(zip(sections, SECTIONS)):
            if si == 0:
                # Only the English Android help carries the Xtream backup-servers
                # paragraph in Start; dropping it makes the section line up in
                # every language (the refresh paragraph after it is kept).
                paras = [p for p in paras if not p.startswith("Xtream logins can list backup servers")]
            out.append(head)
            if rule is None:
                out += paras
                continue
            if len(paras) < len(rule):
                sys.exit(f"{src}: {head} has {len(paras)} paragraphs, expected {len(rule)}; update SECTIONS")
            for b, r in zip(paras, rule):
                if r == DROP:
                    continue
                out.append(b if r == KEEP else EPISODES[lang] if r == "EPISODES" else CALENDAR[lang] if r == "CALENDAR" else NETCAST[lang] if r == "NETCAST" else t[r])
                if r != "s20":
                    continue
                out.append(" ".join(EXTRA[key][ORDER.index(lang)] for key in ["video_cast_help", "video_cast_prepare_help", "video_cast_tracks"]))
        out += ["# CarPlay", t["carplay"], "# Apple TV", t["tv"]]
        out += ["# " + EXTRA["siri_shortcuts"][ORDER.index(lang)], EXTRA["siri_help"][ORDER.index(lang)], EXTRA["siri_tuning_help"][ORDER.index(lang)], EXTRA["spotlight_shortcuts_help"][ORDER.index(lang)], EXTRA["siri_programme_help"][ORDER.index(lang)]]
        out += ["# " + EXTRA["shareplay_help"][ORDER.index(lang)], EXTRA["shareplay_help_body"][ORDER.index(lang)]]
        dest = ROOT / "Resources" / f"{lang}.lproj" / "help.md"
        dest.write_text("\n\n".join(out) + "\n", encoding="utf-8", newline="\n")
        print(lang, len(out), "blocks")


if __name__ == "__main__":
    main()
