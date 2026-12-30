"use client";
import { Languages } from "lucide-react";
import * as React from "react";
import { EN } from "./i18n-en";

const LANGS = [["en", "English"], ["zh", "中文"], ["hi", "हिन्दी"], ["es", "Español"], ["ar", "العربية"], ["fr", "Français"], ["bn", "বাংলা"], ["pt", "Português"], ["ru", "Русский"], ["id", "Indonesia"]];
// urutan kolom: id|en|zh|hi|es|ar|fr|bn|pt|ru
const ROWS = `
Masuk|Sign in|登录|साइन इन|Iniciar sesión|تسجيل الدخول|Connexion|সাইন ইন|Entrar|Войти
Daftar|Register|注册|रजिस्टर|Registrarse|إنشاء حساب|S’inscrire|নিবন্ধন|Registrar|Регистрация
Buat akun|Create account|创建账户|खाता बनाएँ|Crear cuenta|إنشاء حساب|Créer un compte|অ্যাকাউন্ট খুলুন|Criar conta|Создать аккаунт
Panel pengelolaan server|Server management panel|服务器管理面板|सर्वर प्रबंधन पैनल|Panel de gestión de servidores|لوحة إدارة الخوادم|Panneau de gestion des serveurs|সার্ভার ব্যবস্থাপনা প্যানেল|Painel de gestão de servidores|Панель управления серверами
Gunakan email atau username dan password akun kamu.|Use your email or username and password.|使用邮箱或用户名和密码登录。|अपना ईमेल या यूज़रनेम और पासवर्ड डालें।|Usa tu correo o usuario y contraseña.|استخدم بريدك أو اسم المستخدم وكلمة المرور.|Utilisez votre e-mail ou nom d’utilisateur et mot de passe.|আপনার ইমেইল বা ইউজারনেম ও পাসওয়ার্ড দিন।|Use seu e-mail ou usuário e senha.|Введите email или имя пользователя и пароль.
Daftar sebagai pengguna baru.|Register as a new user.|注册新用户。|नए उपयोगकर्ता के रूप में रजिस्टर करें।|Regístrate como usuario nuevo.|سجّل كمستخدم جديد.|Inscrivez-vous comme nouvel utilisateur.|নতুন ব্যবহারকারী হিসেবে নিবন্ধন করুন।|Cadastre-se como novo usuário.|Зарегистрируйте нового пользователя.
Email atau username|Email or username|邮箱或用户名|ईमेल या यूज़रनेम|Correo o usuario|البريد أو اسم المستخدم|E-mail ou nom d’utilisateur|ইমেইল বা ইউজারনেম|E-mail ou usuário|Email или имя пользователя
Password|Password|密码|पासवर्ड|Contraseña|كلمة المرور|Mot de passe|পাসওয়ার্ড|Senha|Пароль
Belum punya akun? Daftar|No account? Register|没有账户？注册|खाता नहीं है? रजिस्टर करें|¿Sin cuenta? Regístrate|ليس لديك حساب؟ سجّل|Pas de compte ? Inscrivez-vous|অ্যাকাউন্ট নেই? নিবন্ধন করুন|Sem conta? Registre-se|Нет аккаунта? Регистрация
Sudah punya akun? Masuk|Have an account? Sign in|已有账户？登录|खाता है? साइन इन करें|¿Ya tienes cuenta? Entra|لديك حساب؟ ادخل|Déjà inscrit ? Connexion|অ্যাকাউন্ট আছে? সাইন ইন|Já tem conta? Entre|Есть аккаунт? Войти
Akun & 2FA|Account & 2FA|账户与 2FA|खाता और 2FA|Cuenta y 2FA|الحساب و2FA|Compte et 2FA|অ্যাকাউন্ট ও 2FA|Conta e 2FA|Аккаунт и 2FA
Lokasi|Locations|位置|स्थान|Ubicaciones|المواقع|Emplacements|অবস্থান|Locais|Локации
Pengguna|Users|用户|उपयोगकर्ता|Usuarios|المستخدمون|Utilisateurs|ব্যবহারকারী|Usuários|Пользователи
Log audit|Audit log|审计日志|ऑडिट लॉग|Auditoría|سجل التدقيق|Journal d’audit|অডিট লগ|Auditoria|Журнал аудита
Ciutkan|Collapse|收起|समेटें|Contraer|طيّ|Réduire|গুটান|Recolher|Свернуть
Cari atau jalankan perintah…|Search or run a command…|搜索或执行命令…|खोजें या कमांड चलाएँ…|Buscar o ejecutar…|ابحث أو نفّذ أمرًا…|Rechercher ou exécuter…|খুঁজুন বা কমান্ড চালান…|Buscar ou executar…|Поиск или команда…
Pelanggan|Customer|客户|ग्राहक|Cliente|عميل|Client|গ্রাহক|Cliente|Клиент
Mulai|Start|启动|शुरू करें|Iniciar|تشغيل|Démarrer|চালু করুন|Iniciar|Запустить
Mulai ulang|Restart|重启|रीस्टार्ट|Reiniciar|إعادة التشغيل|Redémarrer|রিস্টার্ট|Reiniciar|Перезапуск
Hentikan|Stop|停止|रोकें|Detener|إيقاف|Arrêter|বন্ধ করুন|Parar|Остановить
Paksa berhenti|Force stop|强制停止|ज़बरन रोकें|Forzar parada|إيقاف إجباري|Forcer l’arrêt|জোর করে বন্ধ|Forçar parada|Принудительно
Install ulang|Reinstall|重新安装|पुनः इंस्टॉल|Reinstalar|إعادة التثبيت|Réinstaller|পুনরায় ইনস্টল|Reinstalar|Переустановить
Tangguhkan|Suspend|暂停账户|निलंबित करें|Suspender|تعليق|Suspendre|স্থগিত করুন|Suspender|Заблокировать
Berjalan|Running|运行中|चालू|En marcha|قيد التشغيل|En cours|চলছে|Em execução|Работает
Konsol|Console|控制台|कंसोल|Consola|وحدة التحكم|Console|কনসোল|Console|Консоль
File|Files|文件|फ़ाइलें|Archivos|الملفات|Fichiers|ফাইল|Arquivos|Файлы
Pengaturan|Settings|设置|सेटिंग्स|Ajustes|الإعدادات|Paramètres|সেটিংস|Configurações|Настройки
JARINGAN|NETWORK|网络|नेटवर्क|RED|الشبكة|RÉSEAU|নেটওয়ার্ক|REDE|СЕТЬ
Jaringan|Network|网络|नेटवर्क|Red|الشبكة|Réseau|নেটওয়ার্ক|Rede|Сеть
`.trim().split("\n").map((r) => r.split("|"));
const COL = ["id", "en", "zh", "hi", "es", "ar", "fr", "bn", "pt", "ru"];
const DICT = new Map(ROWS.map((r) => [r[0], r]));
const ATTRS = ["placeholder", "title", "aria-label"];
const seen = new WeakMap<Node, Map<string, { src: string; out: string }>>();
let lang = "en";

function tr(node: Node, key: string, value: string) {
  const m = seen.get(node) ?? new Map();
  seen.set(node, m);
  const prev = m.get(key);
  const src: string = prev && prev.out === value ? prev.src : value;
  const hit = DICT.get(src.trim())?.[COL.indexOf(lang)];
  const key_ = src.trim().replace(/\s+/g, " ");
  // bahasa selain Indonesia yang belum punya terjemahan memakai bahasa Inggris
  let en = lang === "id" ? undefined : EN[key_];
  if (!hit && !en && lang !== "id") {
    const x = key_.replace(/^batas (?=[\d.])/, "limit ").replace(/^Tanpa batas$|^tanpa batas$/, "unlimited");
    if (x !== key_) en = x;
  }
  const out = hit || en ? src.replace(src.trim(), () => (hit ?? en)!) : src;
  m.set(key, { src, out });
  return out;
}

// hanya teks yang sama persis dengan kamus; konsol, editor, dan isian pengguna dilewati
function apply() {
  const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
  for (let n: Node | null = w.currentNode; n; n = w.nextNode()) {
    if (n instanceof Element) {
      for (const a of ATTRS) {
        const v = n.getAttribute(a);
        if (v) { const o = tr(n, a, v); if (o !== v) n.setAttribute(a, o); }
      }
    } else if (!n.parentElement?.closest("script,style,textarea,pre,code,.xterm,.monaco-editor,[data-noi18n]")) {
      const v = n.nodeValue ?? "";
      const o = tr(n, "text", v);
      if (o !== v) n.nodeValue = o;
    }
  }
}

export function LanguageSwitcher() {
  const [value, setValue] = React.useState("en");
  React.useEffect(() => setValue(lang), []);
  const pick = (l: string) => {
    lang = l;
    setValue(l);
    try { localStorage.setItem("kv-lang", l); } catch { /* abaikan */ }
    document.documentElement.lang = l;
    apply();
  };
  return (
    <label data-noi18n className="relative flex h-10 shrink-0 items-center gap-1.5 rounded-xl border border-fg/10 px-2.5 text-xs font-semibold uppercase focus-within:border-neon-cyan/60">
      <Languages className="h-4 w-4" aria-hidden />
      {value}
      <select aria-label="Language" value={value} onChange={(e) => pick(e.target.value)} className="absolute inset-0 cursor-pointer bg-bg text-fg opacity-0">
        {LANGS.map(([code, name]) => <option key={code} value={code}>{name}</option>)}
      </select>
    </label>
  );
}

export function I18n() {
  React.useEffect(() => {
    try { const s = localStorage.getItem("kv-lang"); if (s && COL.includes(s)) lang = s; } catch { /* abaikan */ }
    document.documentElement.lang = lang;
    apply();
    const o = new MutationObserver(apply);
    o.observe(document.body, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ATTRS });
    return () => o.disconnect();
  }, []);
  return null;
}
