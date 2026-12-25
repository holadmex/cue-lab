extends RefCounted
## Offline help: curated facts about this build, never an invented answer.
const ENTRIES := [
	[["table size", "medium table", "full table"], "Pick the table size in Settings. Snooker uses the full-size table."],
	[["snooker foul", "foul points"], "A snooker foul gives your opponent at least 4 points, or more if a higher ball was involved."],
	[["free ball"], "After a foul leaves you snookered, you get a free ball: pick any ball to play as if it were the one you need."],
	[["push out", "pushout"], "9-ball can offer a push-out after the break; your opponent then chooses who plays next."],
	[["black after red", "must pot black", "black compulsory"], "After a red you can pot any colour. Black is worth the most: 7 points."],
	[["squirt", "swerve", "throw"], "Spin can push the white slightly off line. COACH's gold marks already allow for it."],
	[["privacy", "delete account"], "The privacy policy is in Guide. Account options are in your profile."],
	[["coach", "ai coach"], "COACH shows you where to aim, what spin to use and how hard to hit. Line up the marks and shoot."],
	[["cue shop", "buy cue", "diamond", "oak"], "In Cue Shop you pick a cue you own or see how to get others. A cue you try with an ad lasts one session."],
	[["avatar", "profile", "picture", "username"], "Open your profile from the menu to change your character and name."],
	[["watch", "auto play", "autoplay"], "Watch shows two computer players. Quick Play is you against the computer."],
	[["difficulty", "easy", "medium", "beginner", "intermediate", "professional"], "Pick Easy, Medium or Professional before you start a game or tournament."],
	[["guide", "aiming", "aim line"], "Drag on the table to aim. GUIDE shows where the balls will go. COACH tells you the whole shot."],
	[["repeat", "retry", "try again"], "In a lesson, Try again puts the balls back. Play the next ball carries on from where the white stopped."],
	[["leave", "exit", "quit"], "Tap Leave to go back to the menu. Leaving a match can count as a loss."],
	[["offline", "internet", "connection"], "Practice works offline. If you bought AI COACH or Pro, COACH works offline too. Matches, tournaments, Friends Hangout and the Store need internet."],
	[["lesson", "lessons", "practice", "replay lesson"], "Open Lessons in Practice. Your first lesson is free. Each next one needs a short ad, or Pro or AI COACH."],
	[["spin panel", "cue panel", "red dot"], "Tap SPIN and drag the red dot to where the cue should hit the white. The ring shows COACH's choice and turns green when you match it."],
	[["ball colour", "ball color", "table colour", "table color"], "Pick the table colour in Settings. Ball colours depend on the game."],
	[["draw", "backspin", "reverse", "screw"], "Hit the white below centre and it comes back after the hit. Hit harder when the white is far from the ball."],
	[["follow", "topspin", "top spin"], "Hit the white above centre and it rolls on after the hit. Use power to choose how far."],
	[["side spin", "sidespin", "english", "left spin", "right spin"], "Hitting the white left or right changes how it bounces off a cushion. Check where the guide says it stops."],
	[["stun", "stop shot"], "Hit a little low so the white slides into the ball. On a straight shot it stops dead; on a cut it goes sideways."],
	[["roll", "rolling", "centre ball", "center ball"], "The white starts rolling on the cloth by itself. A middle hit does not always stop it."],
	[["bank", "cushion angle", "rail angle"], "BANK shows a ball bouncing off a cushion into a pocket. It comes off at about the same angle it went in."],
	[["tcp", "contact point"], "The Contact point lesson in Practice shows where to hit each ball."],
	[["finish", "position play", "next ball"], "The finish mark shows where the white will stop. Aim for an easy next shot, not a perfect spot."],
	[["power", "pace", "speed"], "Pull back and let go to shoot. Pull further to hit harder."],
	[["scratch", "cue ball foul"], "Potting the white is a foul. Your opponent gets the penalty for that game, usually ball in hand."],
	[["ball in hand", "move white"], "Ball in hand: drag the white anywhere allowed. After a foul on the break, and in snooker's D, the area is smaller."],
	[["nine ball", "9 ball", "9ball"], "In 9-ball, always hit the lowest number first. Pot the 9 legally to win."],
	[["snooker", "red before", "red then", "black after"], "Pot a red, then any colour, and repeat. When the reds are gone, pot the colours in order: yellow to black."],
	[["snooker points", "colour points", "color points"], "Snooker points: red 1, yellow 2, green 3, brown 4, blue 5, pink 6, black 7."],
	[["uk 8 ball", "uk 8", "red and yellow", "reds and yellows", "uk rules"], "Pot all your balls (red or yellow), then pot the black to win."],
	[["8 ball", "eight ball", "stripes", "solids"], "Pot all your balls (solids or stripes), then pot the 8 to win. Always hit your own ball first."],
	[["carbon", "cue reward"], "You can buy Carbon. Carbon you win lasts 24 h per reward, at most 48 h ahead, from when you claim it with an ad."],
	[["streak", "streaks", "daily"], "Finish a match each day to keep your streak. Win 5 in a row on Medium, Professional or online to earn Carbon for 24 h."],
	[["tournament", "trophy", "cup"], "Win the quarter-final, semi-final and final to take the cup. Winning it on Medium or Professional also earns Carbon for 24 h."],
	[["restore", "purchase missing", "purchases", "lose my purchases", "my pro", "lost my pro"], "Tap Restore purchases in the Store. Your items come back once the store confirms them."],
	[["unlock", "pro", "coach cost", "coach uses", "rewarded ad"], "Pro gives unlimited COACH. Without it you get free shots each day, and an ad gives 3 more."],
	[["online", "friend", "remote"], "Friends Hangout plays online. To use COACH in a friend game, your friend has to agree."],
	[["sound", "settings", "mute"], "Change the sound in Settings. Fouls still show on screen when sound is off."],
	[["break", "breaking"], "Break first. COACH helps from your next shot."],
	[["timer", "clock", "pause"], "In a match you have 45 seconds for each shot. The clock keeps running while you use COACH or ask a question."],
	[["safety", "snookered", "escape", "out of a snooker", "escape a snooker", "get out of a snooker"], "When there is no good pot, COACH shows a safe shot or a way off the cushion to hit your ball."],
	# fix brief 24 Dec §9.5: "break a cluster" found the break-off, "avoid a snooker" and "the black after the last red"
	# the snooker basics, "recover my account" nothing
	[["cluster", "clusters", "breakout", "split the pack", "split a cluster", "open the pack"], "Split a cluster when it costs nothing: pot an easy ball and let the white roll into the cluster at medium pace. COACH shows a breakout shot when one leaves you a pot."],
	[["avoid a snooker", "avoid snookers", "avoid getting snookered", "not get snookered"], "Leave the white with a clear line to the ball you need next. COACH checks that next ball from where the white will stop."],
	[["last red", "after the last red", "black after the last red"], "After the last red, pot any colour you choose. Then pot the colours in order: yellow, green, brown, blue, pink, black."],
	[["recover my account", "recover account", "account recovery", "lost my account", "lost account", "get my account back", "reinstall", "reinstalled", "reinstalling", "lost my progress"], "Reinstall Cue Lab on the same phone and your account comes back by itself: same name, friends and records, no password. Another phone cannot take it over."],
]
## A question typed in the app's language: its words for each topic, added as the English keyword the answers
## are found by ("efeito lateral" -> "side spin"). Latin-script and Arabic words match whole; Chinese and Thai ones
## anywhere (they are written without spaces between words).
const NATIVE := {
	"pt": {"grupo de bolas": "cluster", "bolas juntas": "cluster", "recuperar conta": "recover account", "recuperar minha conta": "recover account", "efeito para trás": "backspin", "puxada": "backspin", "efeito para frente": "follow", "efeito lateral": "side spin",
		"tacada seca": "stun", "parar a branca": "stun", "tabela": "bank", "força": "power", "branca caiu": "scratch", "encaçapar a branca": "scratch",
		"bola na mão": "ball in hand", "falta": "foul", "regras": "rules", "regra": "rules", "bola 8": "8 ball", "bola 9": "9 ball",
		"pontos": "snooker points", "bola livre": "free ball", "posição": "position play", "posicionamento": "position play", "sequência": "streak",
		"torneio": "tournament", "amigo": "friend", "restaurar": "restore", "loja": "cue shop", "aula": "lesson",
		"sem internet": "offline", "som": "sound", "configurações": "settings", "relógio": "timer", "segurança": "safety",
		"sinucado": "snookered", "dificuldade": "difficulty", "sair": "leave", "perfil": "profile", "cor da mesa": "table colour",
		"saída": "break", "mirar": "aiming", "mira": "aiming", "ponto de contato": "contact point", "faltas": "foul", "aulas": "lesson", "amigos": "friend", "cronômetro": "timer", "tempo da tacada": "timer", "tocar a tabela": "cushion", "toca a tabela": "cushion", "toca na tabela": "cushion", "pontos de falta": "foul points", "seguidas": "streak", "vitórias seguidas": "streak", "tacada seguida": "follow", "sequências": "streak", "tacos": "cue shop", "inglesas": "uk rules", "regras inglesas": "uk rules", "online": "online", "jogo online": "online"},
	"es": {"grupo de bolas": "cluster", "bolas juntas": "cluster", "recuperar cuenta": "recover account", "recuperar mi cuenta": "recover account", "retroceso": "backspin", "efecto atrás": "backspin", "seguimiento": "follow", "efecto arriba": "follow", "efecto lateral": "side spin",
		"golpe seco": "stun", "banda": "bank", "fuerza": "power", "meter la blanca": "scratch", "blanca entró": "scratch", "bola en mano": "ball in hand",
		"falta": "foul", "reglas": "rules", "regla": "rules", "bola 8": "8 ball", "bola 9": "9 ball", "puntos": "snooker points",
		"bola libre": "free ball", "posición": "position play", "racha": "streak", "torneo": "tournament", "amigo": "friend", "restaurar": "restore",
		"tienda": "cue shop", "lección": "lesson", "lecciones": "lesson", "sin conexión": "offline", "sin internet": "offline",
		"sonido": "sound", "ajustes": "settings", "reloj": "timer", "seguridad": "safety", "dificultad": "difficulty",
		"salir": "leave", "perfil": "profile", "color de la mesa": "table colour", "saque": "break", "apuntar": "aiming", "punto de contacto": "contact point", "faltas": "foul", "amigos": "friend", "torneos": "tournament", "temporizador": "timer", "tiempo de tiro": "timer", "toca la banda": "cushion", "tocar la banda": "cushion", "toca banda": "cushion", "puntos de falta": "foul points", "rachas": "streak", "inglesas": "uk rules", "reglas inglesas": "uk rules", "en línea": "online", "juego en línea": "online", "online": "online", "tacos": "cue shop"},
	"ar": {"الدوران الخلفي": "backspin", "دوران جانبي": "side spin", "الدوران الجانبي": "side spin",
		"ضربة التوقف": "stun", "ارتداد": "bank", "القوة": "power", "البيضاء في الجيب": "scratch", "الكرة في اليد": "ball in hand", "خطأ": "foul",
		"القواعد": "rules", "قواعد": "rules", "الكرة 8": "8 ball", "الكرة 9": "9 ball", "سنوكر": "snooker", "النقاط": "snooker points",
		"الكرة الحرة": "free ball", "التمركز": "position play", "تمركز": "position play", "سلسلة": "streak", "بطولة": "tournament", "صديق": "friend",
		"أصدقاء": "friend", "استعادة": "restore", "متجر": "cue shop", "درس": "lesson", "دروس": "lesson", "دون اتصال": "offline",
		"بدون إنترنت": "offline", "الصوت": "sound", "الإعدادات": "settings", "المؤقت": "timer", "ضربة آمنة": "safety",
		"الصعوبة": "difficulty", "مغادرة": "leave", "الملف": "profile", "لون الطاولة": "table colour", "الافتتاح": "break", "التصويب": "aiming",
		"نقطة التماس": "contact point", "الخطأ": "foul", "أخطاء": "foul", "ضربة سحب": "backspin", "الدوران الأمامي": "follow", "ضربة متابعة": "follow", "وقت الضربة": "timer", "الحافة": "cushion", "نقاط الخطأ": "foul points", "البريطانية": "uk rules", "بريطانية": "uk rules", "دفع للخارج": "push out", "السلاسل": "streak", "سلاسل": "streak", "عبر الإنترنت": "online", "أونلاين": "online", "العصي": "cue shop", "بطولات": "tournament"},
	"tr": {"küme*": "cluster", "hesabımı kurtar*": "recover account", "hesap kurtar*": "recover account", "geri falso*": "backspin", "geri çekme*": "backspin", "takip*": "follow", "üst falso*": "follow", "yan falso*": "side spin", "stop vuruşu*": "stun",
		"banda*": "bank", "bant*": "bank", "güç*": "power", "beyaz top girdi*": "scratch", "elde top*": "ball in hand", "faul": "foul", "faulu": "foul", "fauller": "foul", "faullar": "foul", "faulde": "foul", "faulun": "foul", "kural*": "rules",
		"8 top*": "8 ball", "9 top*": "9 ball", "puan*": "snooker points", "serbest top*": "free ball", "pozisyon*": "position play",
		"turnuva*": "tournament", "arkadaş*": "friend", "geri yükle*": "restore", "mağaza*": "cue shop", "ders*": "lesson",
		"çevrimdışı*": "offline", "ayarlar*": "settings", "güvenli*": "safety", "savunma*": "safety",
		"zorluk*": "difficulty", "çık*": "leave", "profil*": "profile", "masa rengi*": "table colour", "açış*": "break", "nişan*": "aiming",
		"temas noktası*": "contact point", "ses": "sound", "sesi": "sound", "sesini": "sound", "galibiyet seri*": "streak", "seri": "streak", "serisi": "streak", "süre": "timer", "süresi": "timer", "zamanlayıcı*": "timer", "banda değ*": "cushion", "banta değ*": "cushion", "faul puanı*": "foul points", "seriler": "streak", "ingiliz*": "uk rules", "çevrimiçi*": "online", "ıstakalar": "cue shop", "sesler": "sound", "sessiz": "sound"},
	"id": {"gerombolan": "cluster", "pulihkan akun": "recover account", "akun hilang": "lost account", "tarik": "backspin", "dorong": "follow", "spin samping": "side spin", "pantul": "bank", "tenaga": "power", "bola putih masuk": "scratch",
		"bola di tangan": "ball in hand", "pelanggaran": "foul", "aturan": "rules", "bola 8": "8 ball", "bola 9": "9 ball", "poin": "snooker points",
		"bola bebas": "free ball", "posisi": "position play", "rentetan": "streak", "turnamen": "tournament", "teman": "friend",
		"pulihkan": "restore", "toko": "cue shop", "pelajaran": "lesson", "tanpa internet": "offline", "suara": "sound",
		"pengaturan": "settings", "main aman": "safety", "kesulitan": "difficulty", "profil": "profile",
		"warna meja": "table colour", "bidik": "aiming", "titik kontak": "contact point", "bantalan": "cushion", "poin pelanggaran": "foul points", "batas waktu": "timer", "pengatur waktu": "timer", "keluar dari": "leave", "cara keluar": "leave", "keluar permainan": "leave", "keluar game": "leave", "daring": "online", "main online": "online"},
	"it": {"grappolo": "cluster", "recuperare account": "recover account", "recuperare il mio account": "recover account", "effetto indietro": "backspin", "retrò": "backspin", "effetto laterale": "side spin", "colpo fermo": "stun",
		"sponda": "bank", "forza": "power", "bianca in buca": "scratch", "palla in mano": "ball in hand", "fallo": "foul", "falli": "foul",
		"regole": "rules", "regola": "rules", "palla 8": "8 ball", "palla 9": "9 ball", "punti": "snooker points", "palla libera": "free ball",
		"posizione": "position play", "torneo": "tournament", "amico": "friend", "amici": "friend", "ripristina": "restore",
		"negozio": "cue shop", "lezione": "lesson", "lezioni": "lesson", "senza internet": "offline", "suono": "sound",
		"audio": "sound", "impostazioni": "settings", "difesa": "safety", "sicurezza": "safety", "difficoltà": "difficulty",
		"esci": "leave", "uscire": "leave", "profilo": "profile", "colore del tavolo": "table colour", "spaccata": "break", "mirare": "aiming",
		"mira": "aiming", "punto di contatto": "contact point", "serie di vittorie": "streak", "timer": "timer", "tempo di tiro": "timer", "tocca la sponda": "cushion", "toccare la sponda": "cushion", "punti di fallo": "foul points", "colpo a seguire": "follow", "effetto in avanti": "follow", "serie": "streak", "inglesi": "uk rules", "regole inglesi": "uk rules", "online": "online", "stecche": "cue shop"},
	"zh": {"球堆": "cluster", "找回账号": "recover account", "恢复账号": "recover account", "缩杆": "backspin", "低杆": "backspin", "跟杆": "follow", "高杆": "follow", "侧旋": "side spin", "加塞": "side spin", "定杆": "stun",
		"翻袋": "bank", "力度": "power", "力量": "power", "母球落袋": "scratch", "自由摆放": "ball in hand", "犯规": "foul", "规则": "rules",
		"八球": "8 ball", "九球": "9 ball", "斯诺克": "snooker", "英式": "uk 8 ball", "分值": "snooker points", "计分": "snooker points",
		"自由球": "free ball", "走位": "position play", "连胜": "streak", "锦标赛": "tournament", "好友": "friend",
		"恢复购买": "restore", "商店": "cue shop", "课程": "lesson", "离线": "offline", "没网": "offline", "声音": "sound",
		"设置": "settings", "计时": "timer", "防守": "safety", "安全球": "safety", "难度": "difficulty", "离开": "leave",
		"退出": "leave", "资料": "profile", "头像": "profile", "球台颜色": "table colour", "开球": "break", "瞄准": "aiming", "接触点": "contact point", "连胜纪录": "streak", "倒计时": "timer", "库边": "cushion", "碰库": "cushion", "犯规分值": "foul points", "犯规扣分": "foul points", "罚分": "foul points", "推出": "push out", "在线": "online", "线上": "online", "8球": "8 ball", "9球": "9 ball", "黑八": "8 ball", "设定": "settings"},
	"zh_Hant": {"球堆": "cluster", "找回帳號": "recover account", "恢復帳號": "recover account", "縮桿": "backspin", "低桿": "backspin", "跟桿": "follow", "高桿": "follow", "側旋": "side spin", "加塞": "side spin", "定桿": "stun",
		"翻袋": "bank", "力度": "power", "力量": "power", "母球落袋": "scratch", "自由擺放": "ball in hand", "犯規": "foul", "規則": "rules",
		"八球": "8 ball", "九球": "9 ball", "司諾克": "snooker", "斯諾克": "snooker", "英式": "uk 8 ball", "分值": "snooker points",
		"計分": "snooker points", "自由球": "free ball", "走位": "position play", "連勝": "streak", "錦標賽": "tournament",
		"好友": "friend", "恢復購買": "restore", "商店": "cue shop", "課程": "lesson", "離線": "offline", "聲音": "sound",
		"設定": "settings", "計時": "timer", "防守": "safety", "安全球": "safety", "難度": "difficulty", "離開": "leave",
		"退出": "leave", "個人資料": "profile", "頭像": "profile", "球台顏色": "table colour", "開球": "break", "瞄準": "aiming", "接觸點": "contact point", "連勝紀錄": "streak", "倒數計時": "timer", "庫邊": "cushion", "碰庫": "cushion", "犯規分值": "foul points", "犯規扣分": "foul points", "罰分": "foul points", "推出": "push out", "線上": "online", "在線": "online", "8球": "8 ball", "9球": "9 ball", "黑八": "8 ball", "設置": "settings", "資料": "profile"},
	"vi": {"cụm bi": "cluster", "khôi phục tài khoản": "recover account", "kéo lùi": "backspin", "xoáy lùi": "backspin", "bi lùi": "backspin", "xoáy theo": "follow", "xoáy lên": "follow",
		"xoáy ngang": "side spin", "xoáy trái": "side spin", "xoáy phải": "side spin", "cú dừng": "stun", "đánh dừng": "stun", "đánh băng": "bank",
		"chạm băng": "cushion", "dội băng": "cushion", "lực đánh": "power", "thanh lực": "power", "bi trắng vào lỗ": "scratch",
		"bóng trắng vào lỗ": "scratch", "bi cái vào lỗ": "scratch", "bóng trong tay": "ball in hand", "bi trong tay": "ball in hand",
		"phạm lỗi": "foul", "luật": "rules", "luật chơi": "rules", "bi 8": "8 ball", "bóng 8": "8 ball", "bi 9": "9 ball",
		"bóng 9": "9 ball", "điểm số": "snooker points", "điểm snooker": "snooker points", "bao nhiêu điểm": "snooker points", "điểm ngắm": "aiming", "tính điểm": "snooker points", "bóng tự do": "free ball", "bi tự do": "free ball",
		"vị trí": "position play", "chạy vị trí": "position play", "đi bi": "position play", "chuỗi": "streak", "chuỗi thắng": "streak",
		"giải đấu": "tournament", "bạn bè": "friend", "kết bạn": "friend", "khôi phục": "restore", "cửa hàng": "cue shop", "bài học": "lesson",
		"ngoại tuyến": "offline", "không có mạng": "offline", "mất mạng": "offline", "âm thanh": "sound", "tắt tiếng": "sound",
		"cài đặt": "settings", "đồng hồ": "timer", "thời gian": "timer", "phòng thủ": "safety", "an toàn": "safety", "độ khó": "difficulty",
		"thoát": "leave", "rời trận": "leave", "rời đi": "leave", "hồ sơ": "profile", "ảnh đại diện": "profile", "màu bàn": "table colour",
		"khai cuộc": "break", "phá bi": "break", "ngắm": "aiming", "điểm tiếp xúc": "contact point", "điểm phạt": "foul points",
		"luật anh": "uk rules", "trực tuyến": "online", "đẩy bóng": "push out",
		"8 bóng": "8 ball", "9 bóng": "9 ball", "8 bi": "8 ball", "9 bi": "9 ball",
		"lỗi là gì": "foul", "lỗi gì": "foul", "các lỗi": "foul"},
	"th": {"กลุ่มลูก": "cluster", "กู้บัญชี": "recover account", "ลูกดึง": "backspin", "ดึงกลับ": "backspin", "ลูกตาม": "follow", "ไหลตาม": "follow", "สปินข้าง": "side spin", "ลูกหยุด": "stun",
		"สตัน": "stun", "แทงชิ่ง": "bank", "ชิ่ง": "bank", "ชนขอบ": "cushion", "ขอบโต๊ะ": "cushion", "พลัง": "power", "แรงแค่ไหน": "power",
		"ลูกขาวลง": "scratch", "วางลูกขาว": "ball in hand", "ฟาวล์": "foul", "กติกา": "rules", "8 บอล": "8 ball", "แปดบอล": "8 ball",
		"9 บอล": "9 ball", "เก้าบอล": "9 ball", "สนุกเกอร์": "snooker", "แต้ม": "snooker points", "ลูกฟรี": "free ball",
		"เดินลูก": "position play", "ต่อเนื่อง": "streak", "ชนะติด": "streak", "ทัวร์นาเมนต์": "tournament", "เพื่อน": "friend",
		"กู้คืน": "restore", "ร้านคิว": "cue shop", "ร้านค้า": "cue shop", "บทเรียน": "lesson", "ออฟไลน์": "offline", "ไม่มีเน็ต": "offline",
		"เสียง": "sound", "ตั้งค่า": "settings", "นาฬิกา": "timer", "หมดเวลา": "timer", "เล่นเซฟ": "safety", "แทงเซฟ": "safety", "ช็อตเซฟ": "safety", "ลูกเซฟ": "safety", "ติดสนุ้ก": "snookered",
		"ความยาก": "difficulty", "ระดับ": "difficulty", "ออกจากเกม": "leave", "ออกจากแมตช์": "leave", "ออกเกม": "leave", "โปรไฟล์": "profile", "สีโต๊ะ": "table colour", "เบรก": "break",
		"เล็ง": "aiming", "จุดสัมผัส": "contact point", "แต้มฟาวล์": "foul points", "กติกาอังกฤษ": "uk rules", "ออนไลน์": "online",
		"พุชเอาต์": "push out", "8บอล": "8 ball", "9บอล": "9 ball", "สนุ้กเกอร์": "snooker", "สนุ้ก": "snooker",
		"สนุ๊กเกอร์": "snooker", "สนุ๊ก": "snooker", "ติดสนุ๊ก": "snookered", "กฎ": "rules", "กฏ": "rules", "ลูกขาวตก": "scratch",
		"ไซด์": "side spin", "สกรู": "backspin", "ชนชิ่ง": "cushion", "โดนชิ่ง": "cushion", "ถึงชิ่ง": "cushion",
		"ไม่โดนชิ่ง": "cushion", "ไม่ถึงชิ่ง": "cushion", "หยุดนิ่ง": "",   # ชิ่ง alone is the BANK button; หยุดนิ่ง (balls at rest) holds ลูกหยุด (stun)
		"ตามลำดับ": ""},   # "in order" holds ลูกตาม (follow): it is used up and stands for nothing
	"fil": {"kumpol": "cluster", "bawiin ang account": "recover account", "pabalikin": "backspin", "pabalik ang puti": "backspin", "tirang pabalik": "backspin", "patuluyin": "follow", "spin sa gilid": "side spin", "kaliwa o kanan": "side spin",
		"banda": "bank", "tumama sa banda": "cushion", "umabot sa banda": "cushion", "patalbog": "bank", "lakas": "power", "gaano kalakas": "power", "pumasok ang puti": "scratch",
		"nahulog ang puti": "scratch", "bola sa kamay": "ball in hand", "patakaran": "rules", "tuntunin": "rules", "puntos": "snooker points",
		"sunod na panalo": "streak", "torneo": "tournament", "paligsahan": "tournament", "kaibigan": "friend", "tindahan": "cue shop",
		"aralin": "lesson", "walang internet": "offline", "tunog": "sound", "orasan": "timer", "oras ng tira": "timer", "hirap": "difficulty",
		"antas": "difficulty", "umalis": "leave", "lumabas": "leave", "karakter": "profile", "kulay ng mesa": "table colour", "tutok": "aiming",
		"tumutok": "aiming", "pagtutok": "aiming", "itutok": "aiming", "mga foul": "foul", "patakarang uk": "uk rules", "uk na patakaran": "uk rules"},
}

## Letters folded before a native word is matched (both sides): accents off, so "leccion" is "lección", "cikis" is
## "çıkış" and "luat" is "luật"; Arabic hamza seats, alef maqsura and taa marbuta in one form; Arabic-Indic digits as 0-9 (second review).
const FOLD := {"á": "a", "à": "a", "â": "a", "ã": "a", "ä": "a", "é": "e", "è": "e", "ê": "e", "ë": "e", "í": "i", "ì": "i", "î": "i",
	"ï": "i", "ı": "i", "ó": "o", "ò": "o", "ô": "o", "õ": "o", "ö": "o", "ú": "u", "ù": "u", "û": "u", "ü": "u", "ç": "c", "ñ": "n",
	"ş": "s", "ğ": "g", "أ": "ا", "إ": "ا", "آ": "ا", "ى": "ي", "ة": "ه", "ؤ": "و", "ئ": "ي", "٠": "0", "١": "1", "٢": "2", "٣": "3",
	"٤": "4", "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9",
	"๐": "0", "๑": "1", "๒": "2", "๓": "3", "๔": "4", "๕": "5", "๖": "6", "๗": "7", "๘": "8", "๙": "9",   # Thai digits
	# Vietnamese, often typed without its marks ("luat choi" is "luật chơi")
	"ả": "a", "ạ": "a", "ă": "a", "ằ": "a", "ắ": "a", "ẳ": "a", "ẵ": "a", "ặ": "a", "ầ": "a", "ấ": "a", "ẩ": "a",
	"ẫ": "a", "ậ": "a", "ẻ": "e", "ẽ": "e", "ẹ": "e", "ề": "e", "ế": "e", "ể": "e", "ễ": "e", "ệ": "e", "ỉ": "i",
	"ĩ": "i", "ị": "i", "ỏ": "o", "ọ": "o", "ồ": "o", "ố": "o", "ổ": "o", "ỗ": "o", "ộ": "o", "ơ": "o", "ờ": "o",
	"ớ": "o", "ở": "o", "ỡ": "o", "ợ": "o", "ủ": "u", "ũ": "u", "ụ": "u", "ư": "u", "ừ": "u", "ứ": "u", "ử": "u",
	"ữ": "u", "ự": "u", "ỳ": "y", "ý": "y", "ỷ": "y", "ỹ": "y", "ỵ": "y", "đ": "d"}
const ID_ENDINGS := ["nya", "kah", "lah", "ku", "mu"]   # "aturannya", "temanku"

static var _split_re: RegEx = null
static var _marks_re: RegEx = null

## The words of a text as they are matched: lower case, folded, split on anything that is not
## a letter or a digit ("¡Reglas!", "bola-8", "(regras)"); Arabic words lose و and ال in front ("والقواعد" is
## "قواعد") and Indonesian words their -nya/-ku/-mu ending.
static func match_words(text: String, lang: String, fold := true) -> PackedStringArray:
	if _split_re == null:
		_split_re = RegEx.create_from_string("[^\\p{L}\\p{N}]+")
		# Arabic vowel marks and tatweel; marks typed as separate characters (a Vietnamese keyboard can send "ậ" as a
		# and two marks): such a word is taken as typed without its marks (second review)
		_marks_re = RegEx.create_from_string("[\\x{064B}-\\x{0652}\\x{0640}\\x{0300}-\\x{036F}]")
	var t := _marks_re.sub(text.to_lower(), "", true)   # Turkish "ÇIKIŞ": I, ı, İ and i all fold to i below
	if fold:
		for k in FOLD:
			t = t.replace(k, FOLD[k])
	var out := PackedStringArray()
	for w in _split_re.sub(t, " ", true).split(" ", false):
		if lang == "ar":
			if w.begins_with("و") and w.length() > 3: w = w.substr(1)
			if w.length() > 4 and w[0] in ["ب", "ك", "ل", "ف"] and w.substr(1).begins_with("ال"): w = w.substr(1)
			if w.begins_with("لل") and w.length() > 4: w = w.substr(2)
			elif w.begins_with("ال") and w.length() > 4: w = w.substr(2)
		elif lang == "id":
			for e in ID_ENDINGS:
				if w.ends_with(e) and w.length() - e.length() >= 4:
					w = w.left(w.length() - e.length())
					break
		out.append(w)
	return out

## The English keywords a question in the app's language stands for ("" when there are none).
## Words match whole, after match_words ("poin" is not "point", "falta" is not "faltam", "سحب" is not "اسحب"); a
## Turkish word ending in "*" is a stem ("kural*" finds "kurallar"); Chinese matches anywhere, in either script, and Thai
## anywhere too.
## Longer phrases go first and use up their words ("pontos de falta" is not also "pontos").
static func native_words(question: String, lang: String) -> String:
	var words: Dictionary = NATIVE.get(lang, {})
	if lang in ["zh", "zh_Hant"]:
		words = NATIVE.zh.merged(NATIVE.zh_Hant)   # 規則 typed in a Simplified app, 规则 in a Traditional one
	if words.is_empty():
		return ""
	var keys: Array = words.keys()
	keys.sort_custom(func(a, b): return a.length() > b.length() or (a.length() == b.length() and a < b))
	var found := []
	if lang in ["zh", "zh_Hant", "th"]:
		var low := question.to_lower()
		for d in FOLD:
			low = low.replace(d, FOLD[d])
		for w in keys:
			var at := low.find(w)
			if at < 0:
				continue
			low = low.left(at) + " ".repeat(w.length()) + low.substr(at + w.length())
			if words[w] != "" and not words[w] in found:
				found.append(words[w])
		return " ".join(found)
	# A Vietnamese word typed with its marks matches them exactly: folded, "đánh bằng" (hit with) would be "đánh băng"
	# (bank) and "bị lùi" (pushed back) "bi lùi" (backspin); a word typed without them matches folded ("keo lui").
	var vi := lang == "vi"
	var said := match_words(question, lang)
	var said_as_typed := match_words(question, lang, false) if vi else said
	for w in keys:
		var stem: bool = w.ends_with("*")
		var want := match_words(w.trim_suffix("*"), lang)
		var want_as_typed := match_words(w.trim_suffix("*"), lang, false) if vi else want
		if want.is_empty():
			continue
		for at in range(said.size() - want.size() + 1):
			var hit := true
			for n in want.size():
				var last: bool = n == want.size() - 1
				var typed: String = said_as_typed[at + n]
				var same: bool = typed == want_as_typed[n] or (typed == said[at + n] and said[at + n] == want[n])
				if not (same or (stem and last and said[at + n].begins_with(want[n]))):
					hit = false
					break
			if not hit:
				continue
			for n in want.size():
				said[at + n] = " "   # used up
				said_as_typed[at + n] = " "
			if words[w] != "" and not words[w] in found:
				found.append(words[w])
			break
	return " ".join(found)

static var _norm_re: RegEx = null
static func normalise(q: String) -> String:
	if _norm_re == null:
		_norm_re = RegEx.new()
		_norm_re.compile("[^a-z0-9 ]")
	return " ".join(_norm_re.sub(q.to_lower(), " ", true).split(" ", false))

## Builds without a store or ads (TestFlight / offline app): answers that would talk about buying or ads.
const FREE_BUILD := {
	"carbon": "Every cue, Carbon too, is already yours in this version. Pick one in Cue Shop.",
	"cue shop": "In Cue Shop you can pick any cue. They are all free in this version.",
	"restore": "There is nothing to buy in this version, so nothing to restore.",
	"unlock": "COACH, BANK and every cue are already unlocked in this version.",
	"lesson": "Open Lessons in Practice. You can play and replay every lesson for free.",
	"offline": "Practice and this help work offline. Quick Play, tournaments and Friends Hangout need internet.",
}
## Ads-only builds (iOS v1.0): optional rewarded ads unlock trials/passes/replays; no in-app purchases yet.
const ADS_ONLY_BUILD := {
	"carbon": "Try Carbon for one session by watching an ad in Cue Shop, or win it for 24 hours from streaks and Medium or Professional tournaments.",
	"cue shop": "In Cue Shop you pick your cue, or watch an ad to try Carbon or Diamond for one session.",
	"restore": "There is nothing to buy in this version, so nothing to restore.",
	"unlock": "You get free COACH shots each day. Watch an ad for more COACH shots, BANK, cue trials or lesson replays.",
	"lesson": "Open Lessons in Practice. Your first lesson is free; each next one needs a short ad.",
	"offline": "Practice and this help work offline. Matches, Friends Hangout and ads need internet.",
}

## The game a question names ("uk 8 ball" is UK, not 8-ball), else the one picked in the help.
static func game_named(q: String, picked: String) -> String:
	var s := " " + q + " "
	if " uk " in s or "red and yellow" in s or "reds and yellows" in s:
		return "uk"
	if " 9 ball " in s or " nine ball " in s or " 9ball " in s:
		return "nine"
	if " 8 ball " in s or " eight ball " in s or " 8ball " in s:
		return "eight"
	if " snooker " in s:
		return "snooker"
	return picked

static func answer(question: String, game := "eight", lang := "") -> String:
	if lang == "":
		lang = App.I18n.active
	var en := native_words(question.left(200), lang)
	var q := normalise(question.left(200))
	if en != "":
		# a question in the app's language: "regras" is the rules, like "rules"; "regras do snooker" keeps its game
		game = game_named(normalise(question.left(200) + " " + en), game)
		var only_rules := Array(en.split(" ")).all(func(w): return w in ["rules", "foul"])   # "regras e faltas"
		q = en.split(" ")[0] if only_rules else normalise(question.left(200) + " " + en)
	game = game_named(q, game)
	var overrides: Dictionary = {} if Shop.iap_enabled else (ADS_ONLY_BUILD if Shop.enabled else FREE_BUILD)
	if not overrides.is_empty() and "restore" in q:
		return overrides.restore
	if not overrides.is_empty() and (" purchase" in " " + q or " buy " in " " + q + " " or " unlock" in " " + q or "rewarded ad" in q or " ads " in " " + q + " "):
		return overrides.unlock
	if q.is_empty(): return "Ask about spin, rules, position, unlocks or settings."
	if "rail" in q or "cushion" in q:
		# "do I have to / need to hit a rail", "is a cushion required", "the rail rule": the after-contact rule (§9.5)
		if "foul" in q or "must" in q or "no ball" in q or "required" in q or "require a" in q or "rail rule" in q or "cushion rule" in q or "after contact" in q \
				or ["have to", "need to"].any(func(w): return (w + " hit") in q or (w + " reach") in q or (w + " touch") in q):
			return "In snooker no ball has to reach a cushion (no after-contact rule). Just hit the right ball first." if game == "snooker" or "snooker" in q else "After you hit your ball, you must pot a ball or send a ball to a cushion, otherwise it is a foul."
	if q in ["rules", "foul", "fouls", "what are the rules", "what is a foul"]:
		return {"eight":"Hit your own group first, then pot a ball or reach a cushion. Pot all your balls before the 8.", "uk":"Hit your red or yellow first, then pot a ball or reach a cushion. Pot all yours before the black.", "nine":"Hit the lowest ball first, then pot a ball or reach a cushion. Pot the 9 legally to win.", "snooker":"Pot a red, then a colour. Hitting the wrong ball first or potting the white is a foul. No cushion is needed."}.get(game, "Choose a game to ask about its rules.")
	var best := 0.0
	var text := "I don't have a reliable offline answer for that. Try asking about spin, rules, position, unlocks or settings."
	# "restore purchases after I reinstall", "my Pro is gone after reinstalling": the store's answer (R63-3, F63-6)
	var about_purchases := "restore" in q or "purchase" in q or " pro " in " " + q + " " or "bought" in q or "paid" in q
	for entry in ENTRIES:
		if about_purchases and entry[0][0] == "recover my account":
			continue
		if entry[0][0] == "last red" and game != "snooker" and not "snooker" in q:
			continue   # UK 8-ball has reds too: its last red is not snooker's (F63-6)
		for keyword in entry[0]:
			var k: String = keyword
			var score := 0.0
			if (" " + k + " ") in (" " + q + " "):
				score = 10 + k.length()
			elif k.length() >= 5:
				# Conservative typo recovery: at most one edit in a whole keyword/token.
				for word in q.split(" "):
					if word.length() >= 5 and _one_edit(word, k): score = maxf(score, 1.0)
			if score > best:
				best = score
				text = entry[1]
				if not overrides.is_empty() and overrides.has(entry[0][0]):
					text = overrides[entry[0][0]]
	return text

static func _one_edit(a: String, b: String) -> bool:
	if abs(a.length() - b.length()) > 1: return false
	var i := 0
	var j := 0
	var edits := 0
	while i < a.length() and j < b.length():
		if a[i] == b[j]: i += 1; j += 1; continue
		edits += 1
		if edits > 1: return false
		if a.length() >= b.length(): i += 1
		if b.length() >= a.length(): j += 1
	return edits + (a.length()-i) + (b.length()-j) <= 1
