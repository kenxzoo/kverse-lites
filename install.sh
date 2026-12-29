#!/usr/bin/env bash
# Installer KVERSE Lite (tanpa Docker), Ubuntu 22.04/24.04 x86_64
set -euo pipefail
C=$'\e[1;36m'; G=$'\e[1;32m'; R=$'\e[1;31m'; Y=$'\e[1;33m'; N=$'\e[0m'
LOG=/var/log/kverse-install.log
STEP=0
die(){ echo "${R}[GAGAL]${N} $*" >&2; exit 1; }
say(){ STEP=$((STEP+1)); printf '\n%s━━━ [%d/8] %s ━━━%s\n' "$C" "$STEP" "$*" "$N"; }
ok(){ echo "${G}  ✔ $*${N}"; }
ask(){ printf '\n%s▶ %s%s\n  %s\n' "$Y" "$1" "$N" "$2"; }
banner(){
  printf '%s' "$C"
  cat <<'A'
 _  ____     _______ ____  ____  _____
| |/ /\ \   / / ____|  _ \/ ___|| ____|
| ' /  \ \ / /|  _| | |_) \___ \|  _|
| . \   \ V / | |___|  _ < ___) | |___
|_|\_\   \_/  |_____|_| \_\____/|_____|   LITE INSTALLER
A
  printf '%s' "$N"
}
[[ $EUID -eq 0 ]] || die "jalankan sebagai root"
[[ $(uname -m) == x86_64 ]] || die "hanya x86_64"

REPO_RAW=https://raw.githubusercontent.com/kenxzoo/kverse-lites/main
DIR=/opt/kverse
ENVF=$DIR/.env
SYSTEMD=0; [[ -d /run/systemd/system ]] && SYSTEMD=1

banner
# ── Data dari pemakai ──
ask "1. Domain panel" "Contoh: panel.domainmu.com (tanpa https://)"
read -rp "  > " DOMAIN
DOMAIN=${DOMAIN// /}; DOMAIN=${DOMAIN,,}
[[ $DOMAIN =~ ^([a-z0-9-]+\.)+[a-z]{2,}$ ]] || die "domain tidak valid"
ask "2. Email admin" "Dipakai untuk login"
read -rp "  > " EMAIL
EMAIL=${EMAIL,,}
[[ $EMAIL =~ ^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$ ]] || die "email tidak valid"
ask "3. Username admin" "3-32 karakter: huruf, angka, _ . -"
read -rp "  > " ADMIN
[[ $ADMIN =~ ^[A-Za-z0-9_.-]{3,32}$ ]] || die "username tidak valid"
ask "4. Password admin" "Minimal 12 karakter. Ketikan tidak ditampilkan."
read -rsp "  > " PASS; echo
[[ ${#PASS} -ge 12 ]] || die "password minimal 12 karakter"
ask "5. Token Cloudflare Tunnel" "Cloudflare > Networking > Tunnels > buat tunnel. Tempel token/perintahnya. Disembunyikan."
read -rsp "  > " TOKEN; echo
TOKEN=${TOKEN%"${TOKEN##*[![:space:]]}"}; TOKEN=${TOKEN##* }
[[ $TOKEN =~ ^eyJ[A-Za-z0-9+/=_-]{20,}$ ]] || die "token tunnel tidak valid (diawali eyJ)"
ok "token diterima (${#TOKEN} karakter)"
exec > >(tee -a "$LOG") 2>&1

# ── Kebutuhan ──
say "Memasang kebutuhan sistem"
export DEBIAN_FRONTEND=noninteractive PRISMA_HIDE_UPDATE_MESSAGE=1
apt-get update
apt-get install -y apt-utils
apt-get install -y curl ca-certificates openssl argon2 postgresql redis-server caddy psmisc git jq unzip xz-utils
say "Memasang Node.js dan cloudflared"
if ! command -v node >/dev/null || (( $(node -p 'process.versions.node.split(".")[0]') < 20 )); then
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
  apt-get install -y nodejs
fi
ok "Node $(node -v)"
if ! command -v cloudflared >/dev/null; then
  curl -fL --progress-bar https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64.deb -o /tmp/cloudflared.deb
  dpkg -i /tmp/cloudflared.deb
fi
ok "$(cloudflared --version)"

# Node.js untuk server milik user (dipakai daemon dari /opt/nodeNN)
for v in 20 22 24; do
  [[ -x /opt/node$v/bin/node ]] && continue
  f=$(curl -fsSL https://nodejs.org/dist/latest-v$v.x/SHASUMS256.txt | grep -o "node-v[0-9.]*-linux-x64.tar.gz")
  mkdir -p /opt/node$v
  curl -fL --progress-bar https://nodejs.org/dist/latest-v$v.x/$f | tar xz -C /opt/node$v --strip-components=1
  ok "Node $v untuk server user"
done

# ── Paket panel ──
say "Mengunduh paket panel"
mkdir -p $DIR/app $DIR/db
curl -fL --progress-bar "$REPO_RAW/prebuilt/kverse.tar.gz?t=$(date +%s)" -o $DIR/kverse.tar.gz
rm -rf $DIR/app && mkdir -p $DIR/app
tar -xzf $DIR/kverse.tar.gz -C $DIR/app
ok "$(find $DIR/app -type f | wc -l) file diekstrak"

# Perbaikan tombol bahasa/tema tertutup form di HP (nama CSS diganti agar cache ikut baru)
NEXT=$(dirname "$(find $DIR/app/apps/web -type d -path '*/.next/static' | head -1)")
for css in "$NEXT"/static/css/*.css; do
  [[ -f $css ]] || continue
  old=$(basename "$css" .css)
  echo '.absolute.right-4.top-4.z-10{z-index:50}' >> "$css"
  mv "$css" "${css%.css}-kv1.css"
  grep -rlF "$old.css" "$NEXT" | xargs -r sed -i "s/$old\.css/$old-kv1.css/g"
done
ok "tombol bahasa & tema diperbaiki"

# Lengkapi terjemahan 10 bahasa
cat > $DIR/lang.js <<'KVLANG'
const path=require("path"),fs=require("fs");
const ROWS=[["Halo,", "Hello,", "你好，", "नमस्ते,", "Hola,", "مرحباً،", "Bonjour,", "হ্যালো,", "Olá,", "Привет,"], ["node online ·", "nodes online ·", "节点在线 ·", "नोड ऑनलाइन ·", "nodos en línea ·", "عقدة متصلة ·", "nœuds en ligne ·", "নোড অনলাইন ·", "nós online ·", "узлов онлайн ·"], ["pengguna", "users", "用户", "उपयोगकर्ता", "usuarios", "مستخدمين", "utilisateurs", "ব্যবহারকারী", "usuários", "пользователей"], ["Server baru", "New server", "新建服务器", "नया सर्वर", "Nuevo servidor", "خادم جديد", "Nouveau serveur", "নতুন সার্ভার", "Novo servidor", "Новый сервер"], ["Total server", "Total servers", "服务器总数", "कुल सर्वर", "Servidores totales", "إجمالي الخوادم", "Total des serveurs", "মোট সার্ভার", "Total de servidores", "Всего серверов"], ["Sedang berjalan", "Running now", "运行中", "चालू", "En ejecución", "قيد التشغيل", "En cours", "চলছে", "Em execução", "Запущено"], ["CPU terpakai", "CPU used", "CPU 使用", "CPU उपयोग", "CPU usada", "استخدام المعالج", "CPU utilisé", "ব্যবহৃত CPU", "CPU usada", "Загрузка CPU"], ["RAM terpakai", "RAM used", "内存使用", "RAM उपयोग", "RAM usada", "الذاكرة المستخدمة", "RAM utilisée", "ব্যবহৃত RAM", "RAM usada", "Использовано RAM"], ["Aktivitas resource (live)", "Resource activity (live)", "资源活动（实时）", "संसाधन गतिविधि (लाइव)", "Actividad de recursos (en vivo)", "نشاط الموارد (مباشر)", "Activité des ressources (direct)", "রিসোর্স কার্যকলাপ (লাইভ)", "Atividade de recursos (ao vivo)", "Нагрузка (в реальном времени)"], ["diperbarui tiap 5 detik", "updates every 5 seconds", "每 5 秒更新", "हर 5 सेकंड में अपडेट", "se actualiza cada 5 s", "يتحدث كل 5 ثوانٍ", "actualisé toutes les 5 s", "প্রতি ৫ সেকেন্ডে আপডেট", "atualiza a cada 5 s", "обновляется каждые 5 с"], ["Semua server", "All servers", "所有服务器", "सभी सर्वर", "Todos los servidores", "كل الخوادم", "Tous les serveurs", "সব সার্ভার", "Todos os servidores", "Все серверы"], ["Server kamu", "Your servers", "你的服务器", "आपके सर्वर", "Tus servidores", "خوادمك", "Vos serveurs", "আপনার সার্ভার", "Seus servidores", "Ваши серверы"], ["Server saya", "My servers", "我的服务器", "मेरे सर्वर", "Mis servidores", "خوادمي", "Mes serveurs", "আমার সার্ভার", "Meus servidores", "Мои серверы"], ["Semua pengguna", "All users", "所有用户", "सभी उपयोगकर्ता", "Todos los usuarios", "كل المستخدمين", "Tous les utilisateurs", "সব ব্যবহারকারী", "Todos os usuários", "Все пользователи"], ["RAM dialokasikan", "RAM allocated", "已分配内存", "आवंटित RAM", "RAM asignada", "الذاكرة المخصصة", "RAM allouée", "বরাদ্দ RAM", "RAM alocada", "Выделено RAM"], ["GB RAM dialokasikan", "GB RAM allocated", "GB 内存已分配", "GB RAM आवंटित", "GB de RAM asignada", "جيجابايت مخصصة", "Go de RAM alloués", "GB RAM বরাদ্দ", "GB de RAM alocada", "ГБ RAM выделено"], ["Disk dialokasikan", "Disk allocated", "已分配磁盘", "आवंटित डिस्क", "Disco asignado", "القرص المخصص", "Disque alloué", "বরাদ্দ ডিস্ক", "Disco alocado", "Выделено диска"], ["Salin", "Copy", "复制", "कॉपी", "Copiar", "نسخ", "Copier", "কপি", "Copiar", "Копировать"], ["Berjalan", "Running", "运行中", "चालू", "En marcha", "يعمل", "Actif", "চলছে", "Rodando", "Работает"], ["Berhenti", "Stopped", "已停止", "बंद", "Detenido", "متوقف", "Arrêté", "বন্ধ", "Parado", "Остановлен"], ["Memulai", "Starting", "启动中", "शुरू हो रहा", "Iniciando", "يبدأ", "Démarrage", "চালু হচ্ছে", "Iniciando", "Запуск"], ["Menghentikan", "Stopping", "停止中", "रुक रहा", "Deteniendo", "يتوقف", "Arrêt", "বন্ধ হচ্ছে", "Parando", "Остановка"], ["Instal gagal", "Install failed", "安装失败", "इंस्टॉल विफल", "Instalación fallida", "فشل التثبيت", "Échec d’installation", "ইনস্টল ব্যর্থ", "Falha na instalação", "Ошибка установки"], ["Terhubung", "Connected", "已连接", "कनेक्टेड", "Conectado", "متصل", "Connecté", "সংযুক্ত", "Conectado", "Подключено"], ["Kembali", "Back", "返回", "वापस", "Volver", "رجوع", "Retour", "ফিরে যান", "Voltar", "Назад"], ["Simpan", "Save", "保存", "सहेजें", "Guardar", "حفظ", "Enregistrer", "সংরক্ষণ", "Salvar", "Сохранить"], ["Simpan perubahan", "Save changes", "保存更改", "बदलाव सहेजें", "Guardar cambios", "حفظ التغييرات", "Enregistrer les modifications", "পরিবর্তন সংরক্ষণ", "Salvar alterações", "Сохранить изменения"], ["Batal", "Cancel", "取消", "रद्द करें", "Cancelar", "إلغاء", "Annuler", "বাতিল", "Cancelar", "Отмена"], ["Hapus", "Delete", "删除", "हटाएँ", "Eliminar", "حذف", "Supprimer", "মুছুন", "Excluir", "Удалить"], ["Tutup", "Close", "关闭", "बंद करें", "Cerrar", "إغلاق", "Fermer", "বন্ধ করুন", "Fechar", "Закрыть"], ["Gagal", "Failed", "失败", "विफल", "Error", "فشل", "Échec", "ব্যর্থ", "Falhou", "Ошибка"], ["Berhasil", "Success", "成功", "सफल", "Éxito", "نجاح", "Réussi", "সফল", "Sucesso", "Успешно"], ["Aktif", "Active", "启用", "सक्रिय", "Activo", "نشط", "Actif", "সক্রিয়", "Ativo", "Активно"], ["Aktifkan", "Enable", "启用", "चालू करें", "Activar", "تفعيل", "Activer", "সক্রিয় করুন", "Ativar", "Включить"], ["Nama", "Name", "名称", "नाम", "Nombre", "الاسم", "Nom", "নাম", "Nome", "Имя"], ["Pemilik", "Owner", "所有者", "मालिक", "Propietario", "المالك", "Propriétaire", "মালিক", "Proprietário", "Владелец"], ["Deskripsi", "Description", "描述", "विवरण", "Descripción", "الوصف", "Description", "বিবরণ", "Descrição", "Описание"], ["Deskripsi (opsional)", "Description (optional)", "描述（可选）", "विवरण (वैकल्पिक)", "Descripción (opcional)", "الوصف (اختياري)", "Description (facultatif)", "বিবরণ (ঐচ্ছিক)", "Descrição (opcional)", "Описание (необязательно)"], ["Node baru", "New node", "新建节点", "नया नोड", "Nuevo nodo", "عقدة جديدة", "Nouveau nœud", "নতুন নোড", "Novo nó", "Новый узел"], ["Lokasi baru", "New location", "新建位置", "नया स्थान", "Nueva ubicación", "موقع جديد", "Nouvel emplacement", "নতুন অবস্থান", "Novo local", "Новая локация"], ["Pengguna baru", "New user", "新建用户", "नया उपयोगकर्ता", "Nuevo usuario", "مستخدم جديد", "Nouvel utilisateur", "নতুন ব্যবহারকারী", "Novo usuário", "Новый пользователь"], ["Egg baru", "New egg", "新建 Egg", "नया Egg", "Nuevo egg", "Egg جديد", "Nouvel egg", "নতুন Egg", "Novo egg", "Новый egg"], ["Nest baru", "New nest", "新建 Nest", "नया Nest", "Nuevo nest", "Nest جديد", "Nouveau nest", "নতুন Nest", "Novo nest", "Новый nest"], ["Buat server", "Create server", "创建服务器", "सर्वर बनाएँ", "Crear servidor", "إنشاء خادم", "Créer le serveur", "সার্ভার তৈরি", "Criar servidor", "Создать сервер"], ["Buat node", "Create node", "创建节点", "नोड बनाएँ", "Crear nodo", "إنشاء عقدة", "Créer le nœud", "নোড তৈরি", "Criar nó", "Создать узел"], ["Buat pengguna", "Create user", "创建用户", "उपयोगकर्ता बनाएँ", "Crear usuario", "إنشاء مستخدم", "Créer l’utilisateur", "ব্যবহারকারী তৈরি", "Criar usuário", "Создать пользователя"], ["Perintah pasang", "Install command", "安装命令", "इंस्टॉल कमांड", "Comando de instalación", "أمر التثبيت", "Commande d’installation", "ইনস্টল কমান্ড", "Comando de instalação", "Команда установки"], ["Nama server", "Server name", "服务器名称", "सर्वर का नाम", "Nombre del servidor", "اسم الخادم", "Nom du serveur", "সার্ভারের নাম", "Nome do servidor", "Имя сервера"], ["Hapus server", "Delete server", "删除服务器", "सर्वर हटाएँ", "Eliminar servidor", "حذف الخادم", "Supprimer le serveur", "সার্ভার মুছুন", "Excluir servidor", "Удалить сервер"], ["Hapus permanen", "Delete permanently", "永久删除", "स्थायी रूप से हटाएँ", "Eliminar definitivamente", "حذف نهائي", "Supprimer définitivement", "স্থায়ীভাবে মুছুন", "Excluir permanentemente", "Удалить навсегда"], ["Unggah", "Upload", "上传", "अपलोड", "Subir", "رفع", "Téléverser", "আপলোড", "Enviar", "Загрузить"], ["Folder", "Folder", "文件夹", "फ़ोल्डर", "Carpeta", "مجلد", "Dossier", "ফোল্ডার", "Pasta", "Папка"], ["File baru", "New file", "新建文件", "नई फ़ाइल", "Nuevo archivo", "ملف جديد", "Nouveau fichier", "নতুন ফাইল", "Novo arquivo", "Новый файл"], ["Folder baru", "New folder", "新建文件夹", "नया फ़ोल्डर", "Nueva carpeta", "مجلد جديد", "Nouveau dossier", "নতুন ফোল্ডার", "Nova pasta", "Новая папка"], ["Folder kosong", "Empty folder", "空文件夹", "खाली फ़ोल्डर", "Carpeta vacía", "مجلد فارغ", "Dossier vide", "খালি ফোল্ডার", "Pasta vazia", "Папка пуста"], ["Ubah nama", "Rename", "重命名", "नाम बदलें", "Renombrar", "إعادة تسمية", "Renommer", "নাম বদলান", "Renomear", "Переименовать"], ["Pilih semua", "Select all", "全选", "सभी चुनें", "Seleccionar todo", "تحديد الكل", "Tout sélectionner", "সব বাছুন", "Selecionar tudo", "Выбрать все"], ["Unggah selesai", "Upload complete", "上传完成", "अपलोड पूरा", "Subida completa", "اكتمل الرفع", "Téléversement terminé", "আপলোড সম্পন্ন", "Envio concluído", "Загрузка завершена"], ["Unggah gagal", "Upload failed", "上传失败", "अपलोड विफल", "Error al subir", "فشل الرفع", "Échec du téléversement", "আপলোড ব্যর্থ", "Falha no envio", "Ошибка загрузки"], ["Perintah console", "Console command", "控制台命令", "कंसोल कमांड", "Comando de consola", "أمر الطرفية", "Commande console", "কনসোল কমান্ড", "Comando do console", "Команда консоли"], ["Ketik perintah lalu Enter…", "Type a command and press Enter…", "输入命令后按回车…", "कमांड लिखें और Enter दबाएँ…", "Escribe un comando y pulsa Enter…", "اكتب أمراً ثم Enter…", "Tapez une commande puis Entrée…", "কমান্ড লিখে Enter চাপুন…", "Digite um comando e Enter…", "Введите команду и Enter…"], ["Server belum berjalan", "Server is not running", "服务器未运行", "सर्वर चालू नहीं है", "El servidor no está en marcha", "الخادم لا يعمل", "Le serveur n’est pas lancé", "সার্ভার চলছে না", "Servidor não está rodando", "Сервер не запущен"], ["Belum ada output. Jalankan server untuk melihat log.", "No output yet. Start the server to see logs.", "暂无输出。启动服务器查看日志。", "अभी कोई आउटपुट नहीं। लॉग देखने के लिए सर्वर चलाएँ।", "Sin salida. Inicia el servidor para ver logs.", "لا مخرجات بعد. شغّل الخادم لعرض السجل.", "Aucune sortie. Démarrez le serveur.", "এখনো আউটপুট নেই। সার্ভার চালু করুন।", "Sem saída. Inicie o servidor para ver logs.", "Нет вывода. Запустите сервер."], ["tanpa batas", "unlimited", "无限制", "असीमित", "sin límite", "بلا حد", "illimité", "সীমাহীন", "ilimitado", "без лимита"], ["Tidak ada hasil", "No results", "无结果", "कोई परिणाम नहीं", "Sin resultados", "لا نتائج", "Aucun résultat", "কোনো ফলাফল নেই", "Sem resultados", "Ничего не найдено"], ["Cari perintah", "Search commands", "搜索命令", "कमांड खोजें", "Buscar comandos", "بحث الأوامر", "Rechercher une commande", "কমান্ড খুঁজুন", "Buscar comandos", "Поиск команд"], ["Ganti password", "Change password", "修改密码", "पासवर्ड बदलें", "Cambiar contraseña", "تغيير كلمة المرور", "Changer le mot de passe", "পাসওয়ার্ড বদলান", "Alterar senha", "Сменить пароль"], ["Simpan password", "Save password", "保存密码", "पासवर्ड सहेजें", "Guardar contraseña", "حفظ كلمة المرور", "Enregistrer le mot de passe", "পাসওয়ার্ড সংরক্ষণ", "Salvar senha", "Сохранить пароль"], ["Password baru", "New password", "新密码", "नया पासवर्ड", "Nueva contraseña", "كلمة مرور جديدة", "Nouveau mot de passe", "নতুন পাসওয়ার্ড", "Nova senha", "Новый пароль"], ["Password saat ini", "Current password", "当前密码", "वर्तमान पासवर्ड", "Contraseña actual", "كلمة المرور الحالية", "Mot de passe actuel", "বর্তমান পাসওয়ার্ড", "Senha atual", "Текущий пароль"], ["Aktifkan 2FA", "Enable 2FA", "启用 2FA", "2FA चालू करें", "Activar 2FA", "تفعيل 2FA", "Activer la 2FA", "2FA চালু করুন", "Ativar 2FA", "Включить 2FA"], ["Buat API key", "Create API key", "创建 API 密钥", "API key बनाएँ", "Crear clave API", "إنشاء مفتاح API", "Créer une clé API", "API key তৈরি", "Criar chave API", "Создать API-ключ"], ["Belum ada server", "No servers yet", "暂无服务器", "अभी कोई सर्वर नहीं", "Aún no hay servidores", "لا خوادم بعد", "Aucun serveur", "এখনো সার্ভার নেই", "Nenhum servidor", "Серверов пока нет"], ["Belum ada node", "No nodes yet", "暂无节点", "अभी कोई नोड नहीं", "Aún no hay nodos", "لا عقد بعد", "Aucun nœud", "এখনো নোড নেই", "Nenhum nó", "Узлов пока нет"], ["Belum ada pengguna", "No users yet", "暂无用户", "अभी कोई उपयोगकर्ता नहीं", "Aún no hay usuarios", "لا مستخدمين بعد", "Aucun utilisateur", "এখনো ব্যবহারকারী নেই", "Nenhum usuário", "Пользователей пока нет"], ["Lewati ke konten", "Skip to content"], ["akan dihapus (harus tanpa server).", "will be deleted (must have no servers)."], ["Akun admin dan pelanggan.", "Admin and customer accounts."], ["Hapus pengguna?", "Delete user?"], ["Pengguna dibuat", "User created"], ["Buat akun admin atau pelanggan.", "Create an admin or customer account."], ["Kembali ke daftar pengguna", "Back to users"], ["Pengguna diperbarui", "User updated"], ["Edit pengguna", "Edit user"], ["Pengguna tidak ditemukan.", "User not found."], ["Kosongkan password bila tidak diubah. Mengganti password mencabut semua sesi pengguna ini.", "Leave the password empty to keep it. Changing it signs this user out everywhere."], ["Buat lokasi pertama", "Create your first location"], ["akan dihapus (harus tanpa node).", "will be deleted (must have no nodes)."], ["Pengelompokan node berdasarkan wilayah atau datacenter.", "Group nodes by region or datacenter."], ["Belum ada lokasi", "No locations yet"], ["Contoh: id-jkt untuk Jakarta.", "Example: id-jkt for Jakarta."], ["Hapus lokasi?", "Delete location?"], ["Simpan lokasi", "Save location"], ["Lokasi mengelompokkan node. Gunakan kode singkat yang mudah dibaca, mis. id-jkt.", "Locations group nodes. Use a short readable code, e.g. id-jkt."], ["Kembali ke daftar lokasi", "Back to locations"], ["Kode singkat", "Short code"], ["Huruf kecil, angka, dan strip", "Lowercase letters, numbers and dashes"], ["Buat node pertama", "Create your first node"], ["dan alokasi portnya akan dihapus. Node harus tidak memiliki server.", "and its port allocations will be deleted. The node must have no servers."], ["VPS fisik tempat container server berjalan. Daemon node terhubung keluar ke panel.", "The VPS where servers run. The node daemon connects out to the panel."], ["Buat lokasi terlebih dulu, lalu tambahkan node dan jalankan perintah pemasangan di VPS node.", "Create a location first, then add a node and run the install command on it."], ["Hapus node?", "Delete node?"], ["RAM dan disk di sini adalah kapasitas yang boleh dialokasikan ke server pelanggan.", "RAM and disk here are the capacity that may be allocated to servers."], ["Overalokasi (%) membuat panel menerima lebih banyak server daripada kapasitas fisik. Pakai dengan hati-hati.", "Overallocation (%) lets the panel accept more servers than physical capacity. Use with care."], ["Batas unggah maksimal 95 MB karena Cloudflare membatasi 100 MB per request.", "Upload limit is at most 95 MB because Cloudflare caps requests at 100 MB."], ["— pilih lokasi —", "— select location —"], ["Edit node", "Edit node"], ["Node diperbarui", "Node updated"], ["Node dibuat. Jalankan perintah pemasangan di VPS node.", "Node created. Run the install command on the node VPS."], ["Gagal menyimpan node", "Failed to save node"], ["Kembali ke daftar node", "Back to nodes"], ["Node adalah VPS tempat container server berjalan. Setelah dibuat, jalankan perintah pemasangan di VPS tersebut.", "A node is the VPS where servers run. After creating it, run the install command there."], ["Nama tampil di panel dan dipakai saat memilih node untuk server baru.", "Shown in the panel and used when picking a node for a new server."], ["Batas unggah (MB)", "Upload limit (MB)"], ["Maks 95 (batas Cloudflare 100 MB)", "Max 95 (Cloudflare limit is 100 MB)"], ["Perintah pasang node", "Node install command"], ["Perintah ini akan membuat token sekali pakai (berlaku 15 menit). Token asli tidak disimpan di panel dan tidak tampil lagi setelah halaman ini ditinggalkan.", "This creates a one-time token (valid 15 minutes). It is not stored in the panel and is not shown again after you leave this page."], ["Buat perintah pasang", "Generate install command"], ["Gagal membuat token", "Failed to create token"], ["Buat perintah pemasangan baru untuk VPS node ini. Token lama otomatis tidak berlaku.", "Generate a new install command for this node. The old token stops working."], ["Tambah rentang", "Add range"], ["Belum ada port. Tambahkan rentang di atas.", "No ports yet. Add a range above."], ["Port yang tersedia untuk server pelanggan. Port yang sudah dipakai server tidak bisa dihapus.", "Ports available to servers. Ports in use cannot be deleted."], ["Tambah rentang port", "Add port range"], ["IP/domain untuk pelanggan", "IP/domain shown to users"], ["Tidak ada catatan", "No entries"], ["Catatan semua aksi penting. Rahasia dan token tidak pernah disimpan.", "Log of all important actions. Secrets and tokens are never stored."], ["Tanpa nest", "No nest"], ["Gagal mengekspor", "Export failed"], ["Template server, dikelompokkan per nest. Format impor dan ekspor sama dengan Pterodactyl (PTDL_v2).", "Server templates grouped by nest. Import/export uses the Pterodactyl format (PTDL_v2)."], ["Belum ada egg", "No eggs yet"], ["Egg bawaan (Node.js & Minecraft) dibuat otomatis oleh installer. Kamu juga bisa mengimpor JSON egg Pterodactyl.", "Default eggs (Node.js & Minecraft) are created by the installer. You can also import Pterodactyl egg JSON."], ["Tanpa deskripsi", "No description"], ["Hapus egg?", "Delete egg?"], ["Perintah (stdin)", "Command (stdin)"], ["Hapus variabel", "Remove variable"], ["Tambah variabel", "Add variable"], ["Simpan egg", "Save egg"], ["Edit egg", "Edit egg"], ["Gagal menyimpan egg", "Failed to save egg"], ["Kembali ke daftar egg", "Back to eggs"], ["Egg adalah template server: image Docker, perintah startup, dan variabel. Egg dikelompokkan dalam nest.", "An egg is a server template: image, startup command and variables. Eggs are grouped into nests."], ["Nest menentukan pengelompokan egg, mis. Minecraft atau Bot WhatsApp.", "Nests group eggs, e.g. Minecraft or WhatsApp Bot."], ["Nama egg", "Egg name"], ["Perintah", "Command"], ["Skrip sh yang dijalankan sekali di container instalasi saat server dibuat.", "Shell script run once when the server is created."], ["Nilai yang bisa diatur saat membuat server. Aturan mengikuti format Pterodactyl saat diekspor.", "Values set when creating a server. Rules follow the Pterodactyl format."], ["Wajib diisi", "Required"], ["Pelanggan boleh ubah", "User can edit"], ["Simpan nest", "Save nest"], ["Nest mengelompokkan egg, mis. Minecraft atau Bot WhatsApp.", "Nests group eggs, e.g. Minecraft or WhatsApp Bot."], ["Nama nest", "Nest name"], ["Yang dikonversi", "What gets converted"], ["Nama, deskripsi, image Docker, startup, cara berhenti, regex status, skrip instalasi, dan path terlarang.", "Name, description, image, startup, stop command, status regex, install script and denied paths."], ["berhasil diimpor.", "imported successfully."], ["JSON terbaca. Lanjutkan untuk memvalidasi dan menyimpan egg.", "JSON loaded. Continue to validate and save the egg."], ["file terlalu besar (maks ±1,9 MB)", "file too large (max ~1.9 MB)"], ["Bukan JSON yang valid", "Not valid JSON"], ["Impor gagal", "Import failed"], ["Unggah file egg Pterodactyl (PTDL_v1 atau PTDL_v2). Sama persis dengan file yang diekspor dari Pterodactyl.", "Upload a Pterodactyl egg file (PTDL_v1 or PTDL_v2), exactly as exported."], ["Berkas", "File"], ["Pilih file .json", "Choose a .json file"], ["Masukkan ke nest", "Add to nest"], ["Buat server pertama", "Create your first server"], ["Semua server di platform.", "All servers on the platform."], ["Pastikan sudah ada node online dan port yang dialokasikan.", "Make sure a node is online and ports are allocated."], ["Tanpa batas", "Unlimited"], ["Port utama harus dari node yang dipilih. Tambahkan port di halaman Node → Port bila daftar kosong.", "The main port must belong to the selected node. Add ports under Node → Port if empty."], ["RAM dan disk adalah batas untuk server ini. Disk bersifat batas lunak yang dipantau berkala.", "RAM and disk are limits for this server. Disk is a soft limit checked periodically."], ["— pilih pemilik —", "— select owner —"], ["— pilih egg —", "— select egg —"], ["— pilih node —", "— select node —"], ["— pilih port —", "— select port —"], ["Server dibuat. Instalasi berjalan di node…", "Server created. Installing on the node…"], ["Gagal membuat server", "Failed to create server"], ["Buat server untuk pelanggan. Pilih egg untuk menentukan template, lalu node dan port utama.", "Create a server for a user. Pick an egg, then a node and main port."], ["Kembali ke daftar server", "Back to servers"], ["Node belum punya port bebas", "Node has no free port"], ["Batas resource", "Resource limits"], ["Tambahkan lapisan keamanan dengan aplikasi autentikator (Google Authenticator, Authy, dll).", "Add security with an authenticator app (Google Authenticator, Authy, etc)."], ["Pindai QR berikut, lalu masukkan kode 6 digit.", "Scan this QR code, then enter the 6-digit code."], ["Kode pemulihan (tampil sekali)", "Recovery codes (shown once)"], ["Untuk menonaktifkan, konfirmasi dengan password dan kode saat ini.", "To disable, confirm with your password and current code."], ["Kode dari aplikasi", "Code from app"], ["Kode 2FA", "2FA code"], ["Tidak ada izin", "No permission"], ["(daftar server),", "(server list),"], ["Buat key", "Create key"], ["Salin sekarang. Token ini tidak akan ditampilkan lagi. Jika hilang, cabut lalu buat ulang.", "Copy it now. This token is not shown again. If lost, revoke and create a new one."], ["tidak bisa dipakai lagi. Skrip yang memakainya akan gagal.", "can no longer be used. Scripts using it will fail."], ["Tidak ada", "None"], ["Admin. Akses ke data seluruh panel lewat /api/application (kompatibel Pterodactyl).", "Admin. Access to all panel data via /api/application (Pterodactyl compatible)."], ["Pelanggan. Akses hanya ke server milik akun ini lewat /api/client (kompatibel Pterodactyl).", "User. Access only to this account's servers via /api/client (Pterodactyl compatible)."], ["Gagal memuat API key", "Failed to load API keys"], ["Gagal membuat API key", "Failed to create API key"], ["Gagal mencabut API key", "Failed to revoke API key"], ["Kunci untuk mengakses API kenverse (kompatibel Pterodactyl) dari skrip atau aplikasi Anda. Token hanya ditampilkan sekali saat dibuat.", "Keys for the kenverse API (Pterodactyl compatible) from your scripts or apps. The token is shown only once."], ["Belum ada API key", "No API keys yet"], ["belum pernah dipakai", "never used"], ["Untuk pengingat, misalnya: skrip bot WA", "A reminder, e.g. WA bot script"], ["Salin token", "Copy token"], ["Gagal mengirim perintah", "Failed to send command"], ["Batas resource (admin)", "Resource limits (admin)"], ["Menghapus server akan menghentikan container dan menghapus seluruh file server di node.", "Deleting stops the server and removes all its files from the node."], ["Semua data", "All data"], ["akan hilang permanen.", "will be permanently lost."], ["Tersimpan. Perubahan berlaku saat server dijalankan ulang.", "Saved. Changes apply after a restart."], ["Tersimpan (node offline: akan disinkronkan saat server dijalankan).", "Saved (node offline: will sync when the server starts)."], ["Gagal menyimpan", "Failed to save"], ["Disk (batas lunak)", "Disk (soft limit)"], ["Hanya admin yang bisa mengubah", "Only admins can change this"], ["Hapus server ini?", "Delete this server?"], ["Gagal menghapus", "Failed to delete"], ["Server tidak ditemukan", "Server not found"], ["(klik Aktifkan di atas).", "(click Enable above)."], ["belum disimpan", "unsaved"], [". Tindakan ini tidak bisa dibatalkan.", ". This cannot be undone."], ["ini", "this"], ["Kompres ke arsip", "Compress to archive"], ["Pindah ke folder", "Move to folder"], ["Gagal memuat", "Failed to load"], ["Ekstraksi dibatalkan. File yang sudah terekstrak tetap ada.", "Extraction cancelled. Extracted files are kept."], ["Ekstraksi gagal", "Extraction failed"], ["Gagal memeriksa status ekstraksi", "Failed to check extraction status"], ["Gagal membatalkan", "Failed to cancel"], ["Perubahan belum disimpan. Tutup editor?", "Unsaved changes. Close the editor?"], ["Perubahan belum disimpan. Buka file lain?", "Unsaved changes. Open another file?"], ["File terlalu besar untuk dibuka di browser (maks 2 MB).", "File too large to open in the browser (max 2 MB)."], ["File biner tidak bisa dilihat di browser.", "Binary files cannot be viewed in the browser."], ["Gagal membuka file", "Failed to open file"], ["Nama arsip tidak valid", "Invalid archive name"], ["Folder tujuan (dari root)", "Target folder (from root)"], ["Nama arsip", "Archive name"], ["Contoh: / untuk root, atau /plugins", "Example: / for root, or /plugins"], ["Hapus permanen?", "Delete permanently?"], ["Ringkasan server kamu", "Overview of your servers"], ["Tambahkan node, lalu buat server pertama dari menu Admin → Server.", "Add a node, then create your first server under Admin → Server."], ["Hubungi admin untuk dibuatkan server.", "Ask an admin to create a server for you."], ["Masukkan kode 2FA dari aplikasi autentikator.", "Enter the 2FA code from your authenticator app."], ["kamu@contoh.com", "you@example.com"], ["Kode 2FA atau kode pemulihan", "2FA or recovery code"], ["Jalankan perintah ini", "Run this command"], ["di VPS node (Ubuntu/Debian, user dengan akses", "on the node VPS (Ubuntu/Debian, a user with access to"], ["Token node (untuk pemasangan manual)", "Node token (manual install)"], ["Token hanya tampil sekali. Jika hilang, buat perintah pasang baru dari halaman Node (token lama langsung tidak berlaku).", "The token is shown once. If lost, generate a new install command from the Node page."], ["Perintah mulai dikirim", "Start command sent"], ["Perintah mulai ulang dikirim", "Restart command sent"], ["Perintah hentikan dikirim", "Stop command sent"], ["Ganti ke tema terang", "Switch to light theme"], ["Ganti ke tema gelap", "Switch to dark theme"], ["Server diaktifkan kembali", "Server unsuspended"], ["Gagal mengubah status server", "Failed to change server status"], ["Admin: Pengguna", "Admin: Users"], ["Ganti tema terang/gelap", "Toggle light/dark theme"], ["Cari halaman, server, atau aksi…", "Search pages, servers or actions…"], ["Gagal memulai install ulang", "Failed to start reinstall"], ["Klik lagi untuk konfirmasi", "Click again to confirm"], ["Tutup menu", "Close menu"], ["Buka pencarian dan perintah", "Open search and commands"], ["Tutup notifikasi", "Close notification"], ["panel server game & bot", "game & bot server panel"]];
const rt='globalThis.__kvT||(globalThis.__kvT=(()=>{const C=["id","en","zh","hi","es","ar","fr","bn","pt","ru"],M=new Map('+JSON.stringify(ROWS)+'.map(r=>[r[0],r]));const g=(k,i)=>{const r=M.get(k);return r&&(r[i]||r[1])};return(s,l,h)=>{const i=C.indexOf(l);if(h||i<1)return h;const d=g(s,i);if(d)return d;let m;if(m=s.match(/^Halo, (.*) 👋$/))return g("Halo,",i)+" "+m[1]+" 👋";if(m=s.match(/^(\\d+\\/\\d+) node online · (\\d+) pengguna$/))return m[1]+" "+g("node online ·",i)+" "+m[2]+" "+g("pengguna",i);if(m=s.match(/^([\\d.,]+ [KMGT]?B) RAM dialokasikan$/))return m[1]+" "+g("RAM dialokasikan",i);if(m=s.match(/^batas (.+)$/))return({zh:"上限",hi:"सीमा",es:"límite",ar:"الحد",fr:"limite",bn:"সীমা",pt:"limite",ru:"лимит"}[l]||"limit")+" "+m[1];if(m=s.match(/^(Hapus|Edit|Pilih|Ubah nama) (.+)$/))return(g(m[1],i)||{Edit:"Edit",Pilih:"Select"}[m[1]])+" "+m[2];}})());\n';
const next=process.argv[2];
const walk=d=>fs.readdirSync(d,{withFileTypes:true}).flatMap(e=>e.isDirectory()?walk(path.join(d,e.name)):[path.join(d,e.name)]);
const re=/,([\w$]+)=null===\(([\w$]+)=([\w$]+)\.get\(([\w$]+)\.trim\(\)\)\)\|\|void 0===\2\?void 0:\2\[([\w$]+)\.indexOf\(([\w$]+)\)\],/g;
const renamed=[];
for(const f of walk(path.join(next,"static","chunks")).filter(f=>f.endsWith(".js"))){
  const s=fs.readFileSync(f,"utf8");
  if(!s.includes("kv-lang")&&!s.includes(".monaco-editor"))continue;
  re.lastIndex=0; if(!re.test(s))continue;
  const out=s.replace(re,(m,c,t,map,o,col,lang)=>`,${c}=globalThis.__kvT(${o}.trim(),${lang},null===(${t}=${map}.get(${o}.trim()))||void 0===${t}?void 0:${t}[${col}.indexOf(${lang})]),`);
  const nf=f.replace(/\.js$/,"-kv2.js"); fs.writeFileSync(nf,rt+out); fs.unlinkSync(f); renamed.push([path.basename(f),path.basename(nf)]);
}
if(!renamed.length){console.error("pola terjemahan tidak ditemukan");process.exit(1)}
for(const f of walk(next)){
  if(!/\.(js|json|html|rsc)$/.test(f))continue;
  let s=fs.readFileSync(f,"utf8"),t=s; for(const [a,b] of renamed)t=t.split(a).join(b);
  if(t!==s)fs.writeFileSync(f,t);
}
console.log("  "+renamed.length+" file bahasa diperbarui");
KVLANG
node $DIR/lang.js "$NEXT"
ok "terjemahan 10 bahasa dilengkapi"

# ── Secret (dipakai ulang kalau sudah ada) ──
if [[ ! -f $ENVF ]]; then
  ( umask 077; cat > $ENVF <<E
DB_PASSWORD=$(openssl rand -hex 24)
AUTH_SECRET=$(openssl rand -hex 32)
ENCRYPTION_KEY=$(openssl rand -hex 32)
WS_JWT_SECRET=$(openssl rand -hex 32)
E
  )
fi
grep -q '^REDIS_PASSWORD=' $ENVF || echo "REDIS_PASSWORD=$(openssl rand -hex 24)" >> $ENVF
get(){ grep "^$1=" $ENVF | cut -d= -f2-; }
DBPW=$(get DB_PASSWORD)

# ── Database ──
say "Menyiapkan database"
if (( SYSTEMD )); then
  systemctl enable --now postgresql redis-server >/dev/null
else
  service postgresql start >/dev/null; service redis-server start >/dev/null
fi
RPW=$(grep '^REDIS_PASSWORD=' $ENVF | cut -d= -f2)
sed -i '/^requirepass /d' /etc/redis/redis.conf
echo "requirepass $RPW" >> /etc/redis/redis.conf
if (( SYSTEMD )); then systemctl restart redis-server; else service redis-server restart >/dev/null; fi
pg(){ (cd /tmp && runuser -u postgres -- psql -v ON_ERROR_STOP=1 -qtA "$@"); }
for _ in {1..30}; do pg -c 'select 1' >/dev/null 2>&1 && break; sleep 1; done
[[ -n $(pg -c "select 1 from pg_roles where rolname='kverse'") ]] || pg -c "create role kverse login"
pg <<< "alter role kverse password '$DBPW'"
[[ -n $(pg -c "select 1 from pg_database where datname='kverse'") ]] || pg -c "create database kverse owner kverse"
export DATABASE_URL=postgresql://kverse:$DBPW@127.0.0.1:5432/kverse

SCHEMA=$(find $DIR/app/apps/web/.next/standalone -path '*/.prisma/client/schema.prisma' | head -1)
[[ -n $SCHEMA ]] || die "schema.prisma tidak ada di paket"
cp "$SCHEMA" $DIR/db/schema.prisma
(cd $DIR/db && npm install --no-save --no-audit --no-fund --loglevel=error prisma@5.22.0 @prisma/client@5.22.0 >/dev/null \
  && ./node_modules/.bin/prisma db push --schema schema.prisma --skip-generate >/dev/null)
# Engine query tidak ikut di paket, salin dari Prisma CLI
LIB=$(find $DIR/db/node_modules -name 'libquery_engine-debian-openssl-3*.so.node' | head -1)
[[ -n $LIB ]] || die "engine Prisma gagal diunduh"
cp "$LIB" "$(dirname "$SCHEMA")/"

# ── Admin ──
ok "tabel database siap"
say "Membuat akun admin"
HASH=$(printf '%s' "$PASS" | argon2 "$(openssl rand -hex 16)" -id -t 3 -m 16 -p 1 -l 32 -e)
pg -d kverse -v e="$EMAIL" -v u="$ADMIN" <<'SQL'
update "User" set email=:'e' where username=:'u' and not exists (select 1 from "User" where email=:'e');
SQL
pg -d kverse -v e="$EMAIL" -v u="$ADMIN" -v h="$HASH" <<'SQL'
insert into "User"(id,email,username,"passwordHash",role,"updatedAt")
values (gen_random_uuid(), :'e', :'u', :'h', 'ADMIN', now())
on conflict (email) do update set "passwordHash"=excluded."passwordHash", role='ADMIN', "updatedAt"=now();
SQL
unset PASS HASH

sed -i '/^\(APP_URL\|DATABASE_URL\|REDIS_URL\|NODE_ENV\|TRUST_PROXY_HOPS\|TUNNEL_TOKEN\|DAEMON_BIN_DIR\)=/d' $ENVF
cat >> $ENVF <<E
APP_URL=https://$DOMAIN
DATABASE_URL=$DATABASE_URL
REDIS_URL=redis://:$RPW@127.0.0.1:6379
NODE_ENV=production
TRUST_PROXY_HOPS=1
TUNNEL_TOKEN=$TOKEN
DAEMON_BIN_DIR=$DIR/daemon-bin
E

# ── Proxy ──
cat > $DIR/Caddyfile <<C
:8080 {
  bind 127.0.0.1
  handle /ws/* {
    reverse_proxy 127.0.0.1:4000
  }
  handle {
    reverse_proxy 127.0.0.1:3000
  }
}
C

WEB=$(dirname "$(find $DIR/app/apps/web/.next/standalone -name server.js -not -path '*/node_modules/*' | head -1)")
NODE=$(command -v node)
cat > $DIR/run-web.sh <<R
#!/bin/sh
set -a; . $ENVF; set +a
export PORT=3000 HOSTNAME=127.0.0.1
cd $WEB && exec $NODE server.js
R
cat > $DIR/run-gateway.sh <<R
#!/bin/sh
set -a; . $ENVF; set +a
export PORT=4000
exec $NODE $DIR/app/apps/gateway/dist/index.mjs
R
cat > $DIR/run-daemon.sh <<R
#!/bin/sh
exec /usr/local/bin/kenverse-daemon
R
cat > $DIR/run-tunnel.sh <<R
#!/bin/sh
set -a; . $ENVF; set +a
exec $(command -v cloudflared) tunnel --no-autoupdate run
R
chmod 700 $DIR/run-*.sh

# ── Jalankan ──
ok "admin $ADMIN siap"
say "Menyiapkan egg, node lokal, dan daemon"
install -m 755 $DIR/app/bin/kenverse-daemon /usr/local/bin/kenverse-daemon
install -D -m 755 $DIR/app/bin/kenverse-daemon $DIR/daemon-bin/kenverse-daemon-linux-amd64
(cd $DIR/db && ./node_modules/.bin/prisma generate --schema schema.prisma >/dev/null)
cat > $DIR/db/seed.mjs <<'KVSEED'
// Mengisi lokasi default dan egg bawaan. Idempoten: yang sudah ada tidak diubah.
import { PrismaClient } from "@prisma/client";

const prisma = new PrismaClient();

const eggs = [
  {
    name: "Node.js (Bot WhatsApp)",
    description: "Bot WhatsApp / aplikasi Node.js. Unggah file lewat tab File atau isi GIT_REPO.",
    dockerImage: "node:22",
    startup: "if [ \"$AUTO_UPDATE\" = \"1\" ] && [ -d .git ]; then if command -v git >/dev/null 2>&1; then git pull; else echo 'AUTO_UPDATE dilewati: image ini tidak punya git'; fi; fi; if [ -n \"$NODE_PACKAGES\" ]; then npm install $NODE_PACKAGES; fi; if [ -n \"$UNNODE_PACKAGES\" ]; then npm uninstall $UNNODE_PACKAGES; fi; if [ -f package.json ]; then npm install --no-audit --no-fund; fi; if [ -n \"$CUSTOM_ENVIRONMENT_VARIABLES\" ]; then IFS=';'; set -f; for line in $CUSTOM_ENVIRONMENT_VARIABLES; do line=$(printf '%s' \"$line\" | sed 's/^ *//;s/ *$//'); if [ -n \"$line\" ]; then export \"$line\"; fi; done; set +f; unset IFS; fi; exec ${CMD_RUN:-npm start}",
    stopType: "SIGNAL",
    stopValue: "SIGTERM",
    startupDoneRegex: null,
    installImage: "alpine:3.20",
    installScript: [
      "set -e",
      "cd /mnt/server",
      "if [ -n \"$GIT_REPO\" ] && [ ! -d .git ]; then",
      "  apk add --no-cache git >/dev/null",
      "  if [ -n \"$GIT_BRANCH\" ]; then git clone --depth 1 --branch \"$GIT_BRANCH\" -- \"$GIT_REPO\" /tmp/repo; else git clone --depth 1 -- \"$GIT_REPO\" /tmp/repo; fi",
      "  cp -a /tmp/repo/. /mnt/server/",
      "fi",
      "if [ ! -f package.json ] && [ -z \"$GIT_REPO\" ]; then",
      "  echo '{\"name\":\"kenverse-bot\",\"version\":\"1.0.0\",\"private\":true,\"main\":\"index.js\",\"scripts\":{\"start\":\"node index.js\"}}' > package.json",
      "  if [ ! -f index.js ]; then echo \"console.log('Halo dari kenverse! Unggah bot kamu lewat tab File.'); setInterval(() => {}, 1 << 30);\" > index.js; fi",
      "fi",
      "echo 'Instalasi selesai.'",
    ].join("\n"),
    fileDenylist: [],
    variables: [
      { name: "Perintah start", description: "Sama seperti CMD_RUN di Pterodactyl. Default npm start (menjalankan script start di package.json).", envKey: "CMD_RUN", defaultValue: "npm start", rules: { type: "string", required: true, regex: "^[A-Za-z0-9 _./:=@-]{1,200}$" }, userViewable: true, userEditable: true },
      { name: "Auto update (git pull)", description: "1 = git pull setiap start. Butuh folder .git dan git; image ini tidak punya git, jadi hanya menampilkan pesan.", envKey: "AUTO_UPDATE", defaultValue: "0", rules: { type: "enum", required: true, options: ["0", "1"] }, userViewable: true, userEditable: true },
      { name: "Paket npm tambahan", description: "Dipasang (npm install) setiap start. Contoh: axios discord.js", envKey: "NODE_PACKAGES", defaultValue: "", rules: { type: "string", required: false, regex: "^[A-Za-z0-9@._/ :=^~+-]{1,500}$" }, userViewable: true, userEditable: true },
      { name: "Paket npm dihapus", description: "Dihapus (npm uninstall) setiap start. Contoh: axios", envKey: "UNNODE_PACKAGES", defaultValue: "", rules: { type: "string", required: false, regex: "^[A-Za-z0-9@._/ :=^~+-]{1,500}$" }, userViewable: true, userEditable: true },
      { name: "Variabel environment", description: "Format KEY=nilai dipisah titik koma, contoh: BOT_TOKEN=abc;OWNER_ID=123", envKey: "CUSTOM_ENVIRONMENT_VARIABLES", defaultValue: "", rules: { type: "string", required: false, regex: "^[\\x20-\\x7E]{1,4000}$" }, userViewable: true, userEditable: true },
      { name: "Repo Git (opsional)", description: "URL https untuk di-clone saat instalasi", envKey: "GIT_REPO", defaultValue: "", rules: { type: "string", required: false, regex: "^https://[A-Za-z0-9._/@:-]{3,200}$" }, userViewable: true, userEditable: false },
      { name: "Branch Git (opsional)", description: null, envKey: "GIT_BRANCH", defaultValue: "", rules: { type: "string", required: false, regex: "^[A-Za-z0-9._/-]{1,64}$" }, userViewable: true, userEditable: false },
    ],
  },
  {
    name: "Minecraft Java (Vanilla)",
    description: "Server Minecraft Java resmi dari Mojang. Versi bisa diatur lewat MC_VERSION.",
    dockerImage: "eclipse-temurin:21-jre",
    startup: "java -Xms128M -Xmx$((SERVER_MEMORY * 85 / 100))M -jar {{JARFILE}} --nogui --port {{SERVER_PORT}}",
    stopType: "COMMAND",
    stopValue: "stop",
    startupDoneRegex: "\\]: Done \\(",
    installImage: "alpine:3.20",
    installScript: [
      "set -e",
      "apk add --no-cache curl jq >/dev/null",
      "cd /mnt/server",
      "if [ \"$EULA\" != \"TRUE\" ]; then echo 'EULA harus TRUE untuk melanjutkan.'; exit 1; fi",
      "M=$(curl -fsSL https://piston-meta.mojang.com/mc/game/version_manifest_v2.json)",
      "V=\"$MC_VERSION\"",
      "if [ \"$V\" = \"latest\" ]; then V=$(echo \"$M\" | jq -r '.latest.release'); fi",
      "U=$(echo \"$M\" | jq -r --arg v \"$V\" '.versions[] | select(.id==$v) | .url')",
      "if [ -z \"$U\" ]; then echo \"Versi $V tidak ditemukan\"; exit 1; fi",
      "J=$(curl -fsSL \"$U\" | jq -r '.downloads.server.url')",
      "echo \"Mengunduh server Minecraft $V ...\"",
      "curl -fsSL -o \"$JARFILE\" \"$J\"",
      "echo 'eula=true' > eula.txt",
      "echo 'Instalasi selesai.'",
    ].join("\n"),
    fileDenylist: [],
    variables: [
      { name: "Versi Minecraft", description: "latest atau nomor versi, mis. 1.21.4", envKey: "MC_VERSION", defaultValue: "latest", rules: { type: "string", required: true, regex: "^(latest|[0-9]+\\.[0-9]+(\\.[0-9]+)?)$" }, userViewable: true, userEditable: false },
      { name: "File server", description: null, envKey: "JARFILE", defaultValue: "server.jar", rules: { type: "string", required: true, regex: "^[a-zA-Z0-9_.-]{1,64}$" }, userViewable: true, userEditable: false },
      { name: "Setujui EULA Minecraft", description: "TRUE berarti kamu menyetujui EULA Mojang", envKey: "EULA", defaultValue: "TRUE", rules: { type: "enum", required: true, options: ["TRUE", "FALSE"] }, userViewable: true, userEditable: false },
    ],
  },
];

try {
  if ((await prisma.location.count()) === 0) {
    await prisma.location.create({ data: { short: "id-1", description: "Indonesia (default)" } });
    console.log("[seed] lokasi default id-1 dibuat");
  }
  const nestFor = async (name) => {
    const nest = await prisma.nest.upsert({
      where: { name },
      update: {},
      create: { name, description: name === "Minecraft" ? "Server Minecraft" : "Bot dan aplikasi Node.js", author: "kenverse" },
    });
    return nest.id;
  };
  for (const { variables, ...egg } of eggs) {
    const nestId = await nestFor(egg.name.includes("Minecraft") ? "Minecraft" : "Bot WhatsApp");
    if (await prisma.egg.findUnique({ where: { name: egg.name } })) {
      await prisma.egg.updateMany({ where: { name: egg.name, nestId: null }, data: { nestId } });
      console.log(`[seed] egg "${egg.name}" sudah ada, dilewati`);
      continue;
    }
    await prisma.egg.create({ data: { ...egg, nestId, author: "kenverse", variables: { create: variables } } });
    console.log(`[seed] egg "${egg.name}" dibuat`);
  }
} finally {
  await prisma.$disconnect();
}
KVSEED
cat > $DIR/db/local-node.mjs <<'KVNODE'
import { PrismaClient } from "@prisma/client";
import { randomBytes, createHash } from "node:crypto";
import { writeFileSync } from "node:fs";
import os from "node:os";
const db = new PrismaClient();
const id = randomBytes(16).toString("hex"), secret = randomBytes(32).toString("base64url");
const auth = { tokenId: id, tokenHash: createHash("sha256").update(secret).digest("hex") };
const loc = await db.location.findFirst();
const node = await db.node.upsert({ where: { name: "lokal" }, update: auth,
  create: { name: "lokal", locationId: loc.id, memoryMb: Math.floor(os.totalmem() / 1048576), diskMb: 10240, ...auth } });
await db.allocation.createMany({ skipDuplicates: true,
  data: Array.from({ length: 10 }, (_, i) => ({ nodeId: node.id, ip: "0.0.0.0", port: 25565 + i })) });
writeFileSync("/etc/kenverse/daemon.json", JSON.stringify({ panelUrl: "http://127.0.0.1:4000", token: `${id}.${secret}`, dataDir: "/var/lib/kenverse" }), { mode: 0o600 });
await db.$disconnect();
KVNODE
mkdir -p /etc/kenverse /var/lib/kenverse; chmod 700 /etc/kenverse; chmod 755 /var/lib/kenverse
(cd $DIR/db && node seed.mjs && node local-node.mjs)
ok "egg dan node 'lokal' siap"

say "Menjalankan panel"
# Matikan proses lama (Next.js mengganti nama prosesnya, jadi dicari lewat port)
stop_old(){
  (( SYSTEMD )) && systemctl stop kverse-web kverse-gateway kverse-daemon kverse-tunnel caddy 2>/dev/null || true
  pkill -f $DIR/loop.sh || true
  pkill -f 'cloudflared tunnel --no-autoupdate run' || true
  pkill -x caddy || true
  pkill -x kenverse-daemon || true
  fuser -k 3000/tcp 4000/tcp 8080/tcp >/dev/null 2>&1 || true
  sleep 2
}
stop_old
: > $DIR/tunnel.log; : > $DIR/daemon.log
if (( SYSTEMD )); then
  for s in web gateway daemon tunnel; do
    cat > /etc/systemd/system/kverse-$s.service <<U
[Unit]
After=network.target postgresql.service redis-server.service
[Service]
ExecStart=$DIR/run-$s.sh
Restart=always
[Install]
WantedBy=multi-user.target
U
  done
  cp $DIR/Caddyfile /etc/caddy/Caddyfile
  systemctl daemon-reload
  systemctl enable kverse-web kverse-gateway kverse-daemon kverse-tunnel caddy >/dev/null 2>&1
  systemctl restart kverse-web kverse-gateway kverse-daemon kverse-tunnel caddy
else
  cat > $DIR/start.sh <<S
#!/bin/bash
# Jalankan ulang panel (server tanpa systemd)
service postgresql start; service redis-server start
pkill -f $DIR/loop.sh; pkill -f 'cloudflared tunnel --no-autoupdate run'; pkill -x caddy; pkill -x kenverse-daemon
fuser -k 3000/tcp 4000/tcp 8080/tcp >/dev/null 2>&1; sleep 2
for s in web gateway daemon tunnel; do setsid nohup $DIR/loop.sh \$s >>$DIR/\$s.log 2>&1 </dev/null & done
setsid nohup caddy run --adapter caddyfile --config $DIR/Caddyfile >>$DIR/caddy.log 2>&1 </dev/null &
S
  cat > $DIR/loop.sh <<L
#!/bin/sh
while true; do $DIR/run-\$1.sh; sleep 3; done
L
  chmod 700 $DIR/start.sh $DIR/loop.sh
  $DIR/start.sh
  ln -sf $DIR/start.sh /usr/local/bin/kverse-restart
fi

# ── Verifikasi ──
say "Mengecek hasil"
for i in {1..60}; do curl -fs -o /dev/null http://127.0.0.1:8080/login && break; printf '.'; sleep 1; done; echo
curl -fs -o /dev/null http://127.0.0.1:8080/login || die "web belum jalan. Cek $DIR/web.log"
ok "web jalan"
RES=$(curl -s -X POST http://127.0.0.1:8080/api/auth/login -H "Origin: https://$DOMAIN" -H 'Content-Type: application/json' -d '{}')
[[ $RES != *bad_origin* ]] || die "web masih memakai domain lama. Restart server lalu ulangi installer."
ok "domain panel cocok"
TUN=0
for i in {1..30}; do
  if (( SYSTEMD )); then LINES=$(journalctl -u kverse-tunnel -n 50 --no-pager); else LINES=$(cat $DIR/tunnel.log); fi
  [[ $LINES == *"Registered tunnel connection"* ]] && { TUN=1; break; }
  sleep 1
done
(( TUN )) && ok "tunnel tersambung" || echo "${R}  ✘ tunnel belum tersambung, cek token. Log: $DIR/tunnel.log${N}"

sleep 5
if (( SYSTEMD )); then systemctl is-active -q kverse-daemon; else pgrep -x kenverse-daemon >/dev/null; fi \
  && ok "daemon jalan (cek status node di panel)" || echo "${R}  ✘ daemon mati. Log: $DIR/daemon.log${N}"

printf '\n%s══════════════ INSTALASI SELESAI ══════════════%s\n' "$G" "$N"
cat <<E

LANGKAH TERAKHIR (sekali saja, di Cloudflare):
  Networking > Tunnels > tunnel kamu > Routes > Add route > Published application
    Hostname : $DOMAIN
    Service  : http://localhost:8080

LOGIN
  Alamat   : https://$DOMAIN
  Username : $ADMIN  (atau $EMAIL)
  Password : ******** (SENSORED)

PERINTAH BERGUNA
E
if (( SYSTEMD )); then
  echo "  Restart : systemctl restart kverse-web kverse-gateway kverse-daemon kverse-tunnel"
  echo "  Log     : journalctl -u kverse-web -f"
else
  echo "  Restart : kverse-restart   (wajib setelah server di-restart)"
  echo "  Log     : tail -f $DIR/web.log $DIR/tunnel.log"
fi
echo "  Log instalasi : $LOG"
