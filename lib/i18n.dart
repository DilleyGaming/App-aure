import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'i18n_mas.dart';

enum Idioma { es, en, ar, fr, ru, hi }

/// Idioma de la app. Al cambiarlo, toda la app se redibuja.
class I18n extends ChangeNotifier {
  I18n._();

  static final I18n i = I18n._();
  static const _almacen = FlutterSecureStorage();

  Idioma idioma = Idioma.es;

  String get codigo => idioma.name;
  bool get rtl => idioma == Idioma.ar;
  TextDirection get direccion => rtl ? TextDirection.rtl : TextDirection.ltr;

  /// Idioma automático: la app contesta en el idioma en que le hablan (y la primera vez
  /// arranca en el idioma del móvil).
  bool automatico = true;

  Future<void> cargar() async {
    final guardado = await _almacen.read(key: 'idioma');
    automatico = (await _almacen.read(key: 'idioma_auto')) != '0';
    if (guardado == null) {
      // Primera vez: el idioma del móvil, si Auré lo habla.
      final delMovil = PlatformDispatcher.instance.locale.languageCode;
      for (final id in Idioma.values) {
        if (id.name == delMovil) idioma = id;
      }
      return;
    }
    for (final id in Idioma.values) {
      if (id.name == guardado) idioma = id;
    }
  }

  Future<void> cambiarAutomatico(bool valor) async {
    automatico = valor;
    notifyListeners();
    await _almacen.write(key: 'idioma_auto', value: valor ? '1' : '0');
  }

  /// «Habla en inglés», «speak Spanish», «تكلم بالعربية»… Cambia de idioma y devuelve la
  /// confirmación ya en el idioma nuevo (null si la frase no es eso).
  Future<String?> cambioPorFrase(String frase) async {
    final f = frase.toLowerCase().trim();
    final pide =
        RegExp(r'^(?:oye\s+)?(?:hablame|háblame|habla|contesta|responde|speak|talk|answer|parle|parlez|говори|बोलो|تكلم|تحدث|كلمني)(?:\s|$)')
                .hasMatch(f) ||
            f.contains('in english') ||
            f.contains('en inglés') ||
            f.contains('en español') ||
            f.contains('بالعربي');
    if (!pide) return null;
    const pistas = <Idioma, List<String>>{
      Idioma.es: [
        'español',
        'castellano',
        'spanish',
        'espagnol',
        'испански',
        'الإسبانية'
      ],
      Idioma.en: [
        'inglés',
        'ingles',
        'english',
        'anglais',
        'английск',
        'الإنجليزية',
        'انجليزي'
      ],
      Idioma.ar: [
        'árabe',
        'arabe',
        'arabic',
        'بالعربية',
        'بالعربي',
        'العربية',
        'арабск'
      ],
      Idioma.fr: [
        'francés',
        'frances',
        'french',
        'français',
        'francais',
        'французск'
      ],
      Idioma.ru: ['ruso', 'russian', 'russe', 'русск', 'по-русски'],
      Idioma.hi: ['hindi', 'हिंदी', 'хинди'],
    };
    for (final e in pistas.entries) {
      if (e.value.any(f.contains)) {
        await cambiar(e.key);
        return t('idioma.cambiado');
      }
    }
    return null;
  }

  /// Adivina el idioma de una frase (escritura o palabras muy comunes). null si no está claro.
  static Idioma? detectar(String frase) {
    final f = ' ${frase.toLowerCase()} ';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(f)) return Idioma.ar;
    if (RegExp(r'[\u0400-\u04FF]').hasMatch(f)) return Idioma.ru;
    if (RegExp(r'[\u0900-\u097F]').hasMatch(f)) return Idioma.hi;
    int cuenta(List<String> palabras) =>
        palabras.where((p) => f.contains(' $p ')).length;
    final en = cuenta([
      'the',
      'please',
      'turn',
      'on',
      'off',
      'what',
      'is',
      'are',
      'my',
      'lights',
      'light',
      'play',
      'open',
      'close',
      'set',
      'how',
      'can',
      'you',
      'and',
      'in',
      'to',
      'it',
      'weather',
      'today'
    ]);
    final es = cuenta([
      'el',
      'la',
      'los',
      'las',
      'por',
      'favor',
      'enciende',
      'apaga',
      'pon',
      'que',
      'qué',
      'de',
      'en',
      'y',
      'mi',
      'luz',
      'luces',
      'abre',
      'cierra',
      'tiempo',
      'hoy',
      'cómo',
      'como',
      'es'
    ]);
    final fr = cuenta([
      'le',
      'les',
      'des',
      'allume',
      'éteins',
      'eteins',
      'mets',
      'est',
      'quel',
      'quelle',
      'lumière',
      'lumiere',
      'ouvre',
      'ferme',
      'merci',
      'aujourd\'hui',
      'et',
      'du'
    ]);
    final mejor = [(Idioma.en, en), (Idioma.es, es), (Idioma.fr, fr)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
    // Solo cuando gana con claridad (dos palabras de ventaja como mínimo).
    if (mejor[0].$2 >= 2 && mejor[0].$2 - mejor[1].$2 >= 2) return mejor[0].$1;
    return null;
  }

  /// Idioma automático: si te hablan en otro idioma, Auré cambia a ese idioma.
  Future<void> seguirFrase(String frase) async {
    if (!automatico) return;
    final d = detectar(frase);
    if (d != null && d != idioma) await cambiar(d);
  }

  /// Se llama al cambiar de idioma (por ejemplo, para traducir los accesos directos).
  static void Function()? alCambiar;

  /// Nombre que el cliente le ha puesto a la asistente (null = Auré).
  static String? nombreAsistente;

  /// Redibuja la app (por ejemplo, al cambiar el nombre de la asistente).
  void refrescar() {
    notifyListeners();
    alCambiar?.call();
  }

  Future<void> cambiar(Idioma nuevo) async {
    idioma = nuevo;
    notifyListeners();
    alCambiar?.call();
    await _almacen.write(key: 'idioma', value: nuevo.name);
  }
}

/// Traduce una clave. Los valores entre llaves {así} se sustituyen.
String t(String clave, [Map<String, String>? valores]) {
  final i = I18n.i.idioma.index;
  // Español, inglés y árabe están aquí; francés, ruso e hindi en i18n_mas.dart (si falta, inglés).
  final propios = i < 3 ? _textos[clave] : textosMas[clave];
  final base = _textos[clave];
  var texto = propios != null
      ? propios[i < 3 ? i : i - 3]
      : (base != null ? base[1] : clave);
  valores?.forEach((k, v) => texto = texto.replaceAll('{$k}', v));
  final propio = I18n.nombreAsistente;
  if (propio != null)
    texto = texto.replaceAll('Auré', propio).replaceAll('أوري', propio);
  return texto;
}

const diasSemana = <List<String>>[
  ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'],
  [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ],
  ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'],
  ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'],
  [
    'понедельник',
    'вторник',
    'среда',
    'четверг',
    'пятница',
    'суббота',
    'воскресенье'
  ],
  ['सोमवार', 'मंगलवार', 'बुधवार', 'गुरुवार', 'शुक्रवार', 'शनिवार', 'रविवार'],
];

const mesesAno = <List<String>>[
  [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre'
  ],
  [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December'
  ],
  [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر'
  ],
  [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre'
  ],
  [
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря'
  ],
  [
    'जनवरी',
    'फ़रवरी',
    'मार्च',
    'अप्रैल',
    'मई',
    'जून',
    'जुलाई',
    'अगस्त',
    'सितंबर',
    'अक्टूबर',
    'नवंबर',
    'दिसंबर'
  ],
];

// [español, inglés, árabe]
const _textos = <String, List<String>>{
  'idioma.cambiado': [
    'Vale, te hablo en español.',
    "Sure, I'll speak English.",
    'حسنًا، سأتحدث بالعربية.'
  ],
  'idioma.auto': ['Idioma automático', 'Automatic language', 'اللغة التلقائية'],
  'idioma.autoSub': [
    'Contesta en el idioma en que le hables',
    'Replies in the language you speak',
    'تردّ باللغة التي تتحدث بها'
  ],
  'fondo.titulo': [
    'Avisos con la app cerrada',
    'Alerts when the app is closed',
    'تنبيهات والتطبيق مغلق'
  ],
  'fondo.sub': [
    'Alarma, agua, humo, puertas y pedidos',
    'Alarm, water, smoke, doors and orders',
    'الإنذار والماء والدخان والأبواب والطلبات'
  ],
  'priv.titulo': ['Privacidad', 'Privacy', 'الخصوصية'],
  'priv.sub': [
    'Qué se guarda y cómo borrarlo',
    'What is stored and how to delete it',
    'ما يُحفظ وكيف تحذفه'
  ],
  'priv.resumen': [
    'Casi todo se queda en tu casa, en tu equipo Home Assistant. Auré no guarda grabaciones de voz ni tus contraseñas. Lo que la casa no sabe resolver sola se lo pregunta a la inteligencia artificial de Auré, en servidores de la Unión Europea. Puedes borrar tus datos cuando quieras desde Ajustes → Privacidad.',
    'Almost everything stays in your home, on your Home Assistant unit. Auré does not keep voice recordings or your passwords. Whatever the home cannot handle on its own is sent to Auré\'s AI, on servers in the European Union. You can delete your data at any time in Settings → Privacy.',
    'تبقى معظم البيانات في منزلك على جهاز Home Assistant. لا يحتفظ أوري بتسجيلات صوتية ولا بكلمات مرورك. ما لا يستطيع المنزل التعامل معه يُرسل إلى ذكاء أوري الاصطناعي على خوادم في الاتحاد الأوروبي. يمكنك حذف بياناتك في أي وقت من الإعدادات ← الخصوصية.'
  ],
  'priv.leer': [
    'Leer la política completa',
    'Read the full policy',
    'اقرأ السياسة كاملة'
  ],
  'priv.acepto': ['Entendido, acepto', 'Got it, I agree', 'فهمت، أوافق'],
  'priv.politica': [
    'Política de privacidad',
    'Privacy policy',
    'سياسة الخصوصية'
  ],
  'priv.politicaSub': [
    'Qué datos, para qué, dónde y cuánto tiempo',
    'What data, why, where and for how long',
    'أي بيانات ولماذا وأين وإلى متى'
  ],
  'priv.borrar': ['Borrar', 'Delete', 'حذف'],
  'priv.borrarIa': [
    'Borrar mis conversaciones',
    'Delete my conversations',
    'حذف محادثاتي'
  ],
  'priv.borrarIaSub': [
    'Se borra lo que has hablado con la inteligencia artificial',
    'Deletes what you have said to the AI',
    'يحذف ما قلته للذكاء الاصطناعي'
  ],
  'priv.pedido': [
    'Pedido. Se borrará en unos minutos.',
    'Requested. It will be deleted in a few minutes.',
    'تم الطلب. سيُحذف خلال دقائق.'
  ],
  'priv.borrarCasa': [
    'Borrar el historial de la casa',
    'Delete the home history',
    'حذف سجل المنزل'
  ],
  'priv.borrarCasaSub': [
    'Estados y registros guardados en Home Assistant. No borra tus aparatos ni tus ajustes.',
    'States and logs stored in Home Assistant. Your devices and settings are kept.',
    'الحالات والسجلات المحفوظة في Home Assistant. تبقى أجهزتك وإعداداتك.'
  ],
  'priv.borrarMovil': [
    'Borrar mis datos de este móvil',
    'Delete my data on this phone',
    'حذف بياناتي من هذا الهاتف'
  ],
  'priv.borrarMovilSub': [
    'Preferencias, historial y perfil de este móvil. La conexión con la casa se mantiene.',
    'Preferences, history and profile on this phone. The connection to the home is kept.',
    'التفضيلات والسجل والملف الشخصي على هذا الهاتف. يبقى الاتصال بالمنزل.'
  ],
  'priv.hecho': ['Borrado.', 'Deleted.', 'تم الحذف.'],
  'priv.contacto': [
    'Para cualquier otra petición sobre tus datos (acceso, corrección, portabilidad), escribe al contacto de privacidad que aparece en la política.',
    'For any other request about your data (access, correction, portability), write to the privacy contact shown in the policy.',
    'لأي طلب آخر بشأن بياناتك (الاطلاع أو التصحيح أو النقل) راسل جهة الخصوصية المذكورة في السياسة.'
  ],
  'talk.sinInternet': [
    'Ahora mismo no tengo internet. Lo de casa lo sigo haciendo (luces, persianas, clima, escenas…), pero esto necesita conexión.',
    "I have no internet right now. I can still handle the home (lights, blinds, climate, scenes…), but this needs a connection.",
    'لا يوجد اتصال بالإنترنت الآن. ما زلت أتحكم بالمنزل (الأضواء والستائر والتكييف والمشاهد…)، لكن هذا يحتاج إلى اتصال.'
  ],
  // General
  'app.lema': [
    'Tu casa, en buenas manos.',
    'Your home, in good hands.',
    'منزلك في أيدٍ أمينة.'
  ],
  'saludo.manana': ['Buenos días', 'Good morning', 'صباح الخير'],
  'saludo.tarde': ['Buenas tardes', 'Good afternoon', 'مساء الخير'],
  'saludo.noche': ['Buenas noches', 'Good evening', 'مساء الخير'],
  'comun.borrar': ['Borrar', 'Delete', 'حذف'],
  'comun.cancelar': ['Cancelar', 'Cancel', 'إلغاء'],
  'comun.guardar': ['Guardar', 'Save', 'حفظ'],
  'comun.mostrar': ['Mostrar', 'Show', 'إظهار'],
  'comun.ocultar': ['Ocultar', 'Hide', 'إخفاء'],
  'comun.cerrar': ['Cerrar', 'Close', 'إغلاق'],
  'estado.local': ['Control local', 'Local control', 'تحكم محلي'],
  'estado.remoto': ['Acceso remoto', 'Remote access', 'وصول عن بُعد'],
  'estado.conectando': ['Conectando', 'Connecting', 'جارٍ الاتصال'],
  'estado.sinConexion': ['Sin conexión', 'Offline', 'غير متصل'],
  'accion.dispositivo': ['el dispositivo', 'the device', 'الجهاز'],
  'accion.sinConfirmacion': [
    'No se ha podido confirmar la orden. Puede que la casa sí la haya recibido; comprueba el estado antes de repetirla.',
    'The command could not be confirmed. Your home may still have received it; check the current state before trying again.',
    'تعذر تأكيد الأمر. ربما يكون المنزل قد استلمه؛ تحقق من الحالة قبل المحاولة مرة أخرى.'
  ],
  'accion.rechazada': [
    'Home Assistant no ha podido completar la orden para {d}.',
    'Home Assistant could not complete the command for {d}.',
    'لم يتمكن Home Assistant من تنفيذ الأمر لـ {d}.'
  ],

  // Resumen
  'resumen.conectando': [
    'Conectando con tu casa…',
    'Connecting to your home…',
    'جارٍ الاتصال بمنزلك…'
  ],
  'resumen.sinConexion': [
    'Sin conexión con la casa',
    'No connection to your home',
    'لا يوجد اتصال بالمنزل'
  ],
  'resumen.lucesApagadas': [
    'Todas las luces apagadas',
    'All lights are off',
    'جميع الأضواء مطفأة'
  ],
  'resumen.unaLuz': ['1 luz encendida', '1 light on', 'ضوء واحد مضاء'],
  'resumen.nLuces': [
    '{n} luces encendidas',
    '{n} lights on',
    '{n} أضواء مضاءة'
  ],
  'resumen.dentro': ['{t} °C dentro', '{t} °C inside', '{t} °م في الداخل'],

  // Errores
  'error.token': [
    'El token no es válido.',
    'The token is not valid.',
    'رمز الوصول غير صالح.'
  ],
  'error.respuesta': [
    'La casa respondió con un error ({c}).',
    'Your home replied with an error ({c}).',
    'أرسل المنزل خطأً ({c}).'
  ],
  'error.conexion': [
    'No puedo conectar con la casa. Revisa la dirección.',
    "I can't reach your home. Check the address.",
    'لا أستطيع الوصول إلى منزلك. تحقّق من العنوان.',
  ],

  // Conectar
  'conectar.direccion': [
    'Dirección de la casa',
    'Home address',
    'عنوان المنزل'
  ],
  'conectar.token': ['Token de acceso', 'Access token', 'رمز الوصول'],
  'conectar.boton': [
    'Conectar con mi casa',
    'Connect to my home',
    'اتصل بمنزلي'
  ],
  'conectar.conectando': ['Conectando…', 'Connecting…', 'جارٍ الاتصال…'],
  'conectar.faltan': [
    'Escribe la dirección y el token.',
    'Enter the address and the token.',
    'أدخل العنوان والرمز.'
  ],
  'conectar.fallo': [
    'No he podido conectar con la casa.',
    "I couldn't connect to your home.",
    'تعذّر الاتصال بمنزلك.'
  ],
  'conectar.ayuda': [
    'El token se crea en Home Assistant: tu perfil → Seguridad → Tokens de acceso de larga duración.',
    'Create the token in Home Assistant: your profile → Security → Long-lived access tokens.',
    'يُنشأ الرمز في Home Assistant: ملفك الشخصي ← الأمان ← رموز الوصول طويلة الأمد.',
  ],

  // Navegación y ajustes
  'nav.inicio': ['Inicio', 'Home', 'الرئيسية'],
  'nav.aure': ['Auré', 'Auré', 'أوري'],
  'nav.casa': ['Casa', 'Home controls', 'المنزل'],
  'nav.habitaciones': ['Habitaciones', 'Rooms', 'الغرف'],
  'nav.escenas': ['Escenas', 'Scenes', 'المشاهد'],
  'nav.ajustes': ['Ajustes', 'Settings', 'الإعدادات'],
  'experiencia.titulo': [
    'Experiencia de navegación',
    'Navigation experience',
    'تجربة التنقل'
  ],
  'experiencia.simplificada': [
    'Simplificada · Inicio, Auré y Casa',
    'Simplified · Home, Auré and controls',
    'مبسطة · الرئيسية وأوري والمنزل'
  ],
  'experiencia.clasica': [
    'Clásica · cuatro pantallas',
    'Classic · four screens',
    'كلاسيكية · أربع شاشات'
  ],
  'hablar.boton': ['Hablar con Auré', 'Talk to Auré', 'تحدّث مع أوري'],
  'ajustes.conectada': [
    'Conectada a {url}',
    'Connected to {url}',
    'متصل بـ {url}'
  ],
  'ajustes.seccionPersonal': ['Personal', 'Personal', 'شخصي'],
  'ajustes.seccionCasa': ['Casa', 'Home', 'المنزل'],
  'ajustes.seccionAdmin': ['Administración', 'Administration', 'الإدارة'],
  'ajustes.preferencias': ['Mis preferencias', 'My preferences', 'تفضيلاتي'],
  'ajustes.preferenciasSub': [
    'Temperatura, luz, idioma y perfil',
    'Temperature, light, language and profile',
    'الحرارة والإضاءة واللغة والملف الشخصي'
  ],
  'ajustes.reposo': [
    'Ver el modo reposo',
    'Show rest mode',
    'عرض وضع الاستراحة'
  ],
  'ajustes.reposoSub': [
    'Así se ve una tablet de pared en espera',
    'How a wall tablet looks while waiting',
    'هكذا تبدو اللوحة الجدارية في وضع الانتظار'
  ],
  'ajustes.desconectar': [
    'Desconectar esta casa',
    'Disconnect this home',
    'فصل هذا المنزل'
  ],
  'aviso.cambiar': ['Cambiar', 'Change', 'تغيير'],

  // Inicio
  'inicio.luces': ['luces encendidas', 'lights on', 'أضواء مضاءة'],
  'inicio.dentro': ['dentro', 'inside', 'في الداخل'],
  'inicio.sonando': ['sonando', 'playing', 'قيد التشغيل'],
  'inicio.verTodas': ['Ver todas', 'See all', 'عرض الكل'],
  'inicio.tuDia': ['Tu día', 'Your day', 'يومك'],
  'reposo.pista': [
    'Di «{p}» o toca la pantalla',
    'Say "{p}" or tap the screen',
    'قل «{p}» أو المس الشاشة'
  ],
  'reposo.toca': ['Toca la pantalla', 'Tap the screen', 'المس الشاشة'],

  // Resumen del día
  'brief.fuera': [
    'Fuera {t} °C, {c}.',
    'Outside {t} °C, {c}.',
    'في الخارج {t} °م، {c}.'
  ],
  'brief.dentro': ['Dentro {t} °C.', 'Inside {t} °C.', 'في الداخل {t} °م.'],
  'brief.sinEventos': [
    'No tienes nada en la agenda hoy.',
    'Nothing on your calendar today.',
    'لا شيء في جدولك اليوم.'
  ],
  'brief.eventos': ['Hoy: {lista}.', 'Today: {lista}.', 'اليوم: {lista}.'],
  'brief.persianas': [
    '{n} persianas abiertas.',
    '{n} blinds open.',
    '{n} ستائر مفتوحة.'
  ],
  'brief.musica': [
    'Hay música sonando.',
    'Music is playing.',
    'هناك موسيقى قيد التشغيل.'
  ],
  'brief.todoDia': ['todo el día', 'all day', 'طوال اليوم'],
  'tiempo.sunny': ['soleado', 'sunny', 'مشمس'],
  'tiempo.clear-night': ['despejado', 'clear', 'صافٍ'],
  'tiempo.cloudy': ['nublado', 'cloudy', 'غائم'],
  'tiempo.partlycloudy': [
    'parcialmente nublado',
    'partly cloudy',
    'غائم جزئياً'
  ],
  'tiempo.rainy': ['lluvioso', 'rainy', 'ممطر'],
  'tiempo.pouring': ['lluvia fuerte', 'heavy rain', 'أمطار غزيرة'],
  'tiempo.snowy': ['nieve', 'snow', 'ثلوج'],
  'tiempo.fog': ['niebla', 'fog', 'ضباب'],
  'tiempo.windy': ['viento', 'windy', 'عاصف'],
  'tiempo.lightning': ['tormenta', 'thunderstorm', 'عاصفة رعدية'],
  'tiempo.lightning-rainy': [
    'tormenta con lluvia',
    'storm with rain',
    'عاصفة ممطرة'
  ],
  'tiempo.hail': ['granizo', 'hail', 'برد'],
  'tiempo.exceptional': ['tiempo extremo', 'extreme weather', 'طقس استثنائي'],

  // Habitaciones
  'hab.subtitulo': [
    'Toca una para ver y controlar sus aparatos',
    'Tap one to see and control its devices',
    'المس غرفة لعرض أجهزتها والتحكم بها'
  ],
  'hab.otros': ['Otros dispositivos', 'Other devices', 'أجهزة أخرى'],
  'hab.vacia': [
    'Aún no hay aparatos en esta casa.',
    'There are no devices in this home yet.',
    'لا توجد أجهزة في هذا المنزل بعد.'
  ],
  'hab.aparatos': ['{n} aparatos', '{n} devices', '{n} أجهزة'],
  'hab.activos': ['{a} de {n} activos', '{a} of {n} active', '{a} من {n} نشطة'],
  'hab.apagarLuces': ['Apagar luces', 'Lights off', 'إطفاء الأضواء'],
  'hab.consejo': [
    'Consejo: asigna tus aparatos a habitaciones en Home Assistant (Configuración → Áreas) y aparecerán aquí organizados.',
    "Tip: assign your devices to rooms in Home Assistant (Settings → Areas) and they'll appear here organised.",
    'نصيحة: خصّص أجهزتك للغرف في Home Assistant (الإعدادات ← المناطق) وستظهر هنا مرتّبة.',
  ],

  // Administración visual (solo propietarios)
  'admin.confirmar': ['Confirmar cambio', 'Confirm change', 'تأكيد التغيير'],
  'admin.aplicar': ['Aplicar', 'Apply', 'تطبيق'],
  'admin.aplicado': ['Cambio aplicado', 'Change applied', 'تم تطبيق التغيير'],
  'admin.deshacer': ['Deshacer', 'Undo', 'تراجع'],
  'admin.confirmarDeshacer': ['Confirmar deshacer', 'Confirm undo', 'تأكيد التراجع'],
  'admin.deshacido': ['Cambio deshecho', 'Change undone', 'تم التراجع عن التغيير'],
  'admin.error': ['No se ha podido completar el cambio', 'The change could not be completed', 'تعذر إكمال التغيير'],
  'admin.cambiarNombre': ['Cambiar nombre', 'Change name', 'تغيير الاسم'],
  'admin.mover': ['Mover a otra estancia', 'Move to another room', 'نقل إلى غرفة أخرى'],
  'admin.color': ['Color', 'Colour', 'اللون'],
  'admin.aliases': ['También se llama…', 'Also known as…', 'يُسمى أيضًا…'],
  'admin.aliasesAyuda': ['Nombres separados por comas', 'Names separated by commas', 'أسماء مفصولة بفواصل'],
  'admin.sinAliases': ['Sin otros nombres', 'No other names', 'لا أسماء أخرى'],
  'admin.crearEstancia': ['Crear estancia', 'Create room', 'إنشاء غرفة'],
  'admin.renombrarEstancia': ['Renombrar estancia', 'Rename room', 'إعادة تسمية الغرفة'],
  'admin.borrarEstancia': ['Borrar estancia', 'Delete room', 'حذف الغرفة'],

  // Escenas
  'esc.subtitulo': [
    'Toda la casa cambia con un solo toque',
    'Your whole home changes with one touch',
    'يتغيّر منزلك كله بلمسة واحدة'
  ],
  'esc.bienvenida': ['Bienvenida', 'Welcome', 'ترحيب'],
  'esc.bienvenidaSub': [
    'Tu luz y tu temperatura favoritas',
    'Your favourite light and temperature',
    'ضوؤك وحرارتك المفضّلان'
  ],
  'esc.cena': ['Modo cena', 'Dinner', 'وضع العشاء'],
  'esc.cenaSub': [
    'Ambiente suave al 30 %',
    'Soft ambience at 30%',
    'أجواء هادئة بنسبة 30٪'
  ],
  'esc.noches': ['Buenas noches', 'Good night', 'تصبح على خير'],
  'esc.nochesSub': [
    'Apaga luces y baja persianas',
    'Lights off and blinds down',
    'إطفاء الأضواء وإنزال الستائر'
  ],
  'esc.salgo': ['Salgo de casa', 'Leaving home', 'مغادرة المنزل'],
  'esc.salgoSub': [
    'Todo apagado y música en pausa',
    'Everything off and music paused',
    'إطفاء كل شيء وإيقاف الموسيقى'
  ],
  'esc.tuyas': ['Tus escenas', 'Your scenes', 'مشاهدك'],
  'esc.crear': ['Crear escena', 'Create scene', 'إنشاء مشهد'],
  'esc.crearSub': [
    'Elige aparatos y cómo quedan',
    'Choose devices and how they look',
    'اختر الأجهزة وحالتها'
  ],
  'esc.borrar': [
    '¿Borrar la escena «{n}»?',
    'Delete the scene "{n}"?',
    'حذف المشهد «{n}»؟'
  ],
  'esc.mantenerBorrar': [
    'Mantén pulsada una escena para borrarla.',
    'Long-press a scene to delete it.',
    'اضغط مطولاً على مشهد لحذفه.'
  ],

  // Editor de escenas
  'editor.titulo': ['Nueva escena', 'New scene', 'مشهد جديد'],
  'editor.nombre': ['Nombre de la escena', 'Scene name', 'اسم المشهد'],
  'editor.icono': ['Icono', 'Icon', 'الأيقونة'],
  'editor.aparatos': ['Aparatos', 'Devices', 'الأجهزة'],
  'editor.ayuda': [
    'Activa los aparatos que formarán parte de la escena y elige cómo deben quedar.',
    'Switch on the devices that will be part of the scene and choose how they should be.',
    'فعّل الأجهزة التي ستكون جزءاً من المشهد واختر حالتها.',
  ],
  'editor.faltaNombre': [
    'Ponle un nombre a la escena.',
    'Give the scene a name.',
    'أعطِ المشهد اسماً.'
  ],
  'editor.faltaAparato': [
    'Elige al menos un aparato.',
    'Choose at least one device.',
    'اختر جهازاً واحداً على الأقل.'
  ],
  'editor.sinPermiso': [
    'Solo el propietario puede guardar escenas.',
    'Only the owner can save scenes.',
    'يمكن للمالك فقط حفظ المشاهد.'
  ],
  'editor.error': [
    'No he podido guardar la escena.',
    "I couldn't save the scene.",
    'تعذّر حفظ المشهد.'
  ],
  'editor.guardada': [
    'Escena guardada. Ya puedes pedírsela a Auré por su nombre.',
    'Scene saved. You can now ask Auré for it by name.',
    'تم حفظ المشهد. يمكنك الآن طلبه من أوري باسمه.',
  ],

  // Aparatos
  'disp.encendida': ['Encendida', 'On', 'مضاء'],
  'disp.apagada': ['Apagada', 'Off', 'مطفأ'],
  'disp.encendido': ['Encendido', 'On', 'يعمل'],
  'disp.apagado': ['Apagado', 'Off', 'متوقف'],
  'disp.abierta': ['Abierta', 'Open', 'مفتوحة'],
  'disp.cerrada': ['Cerrada', 'Closed', 'مغلقة'],
  'disp.abriendo': ['Abriendo…', 'Opening…', 'جارٍ الفتح…'],
  'disp.cerrando': ['Cerrando…', 'Closing…', 'جارٍ الإغلاق…'],
  'disp.subir': ['Subir', 'Up', 'رفع'],
  'disp.parar': ['Parar', 'Stop', 'إيقاف'],
  'disp.bajar': ['Bajar', 'Down', 'خفض'],
  'clima.heat': ['Calefacción', 'Heating', 'تدفئة'],
  'clima.cool': ['Frío', 'Cooling', 'تبريد'],
  'clima.auto': ['Automático', 'Auto', 'تلقائي'],
  'clima.dry': ['Deshumidificar', 'Dry', 'تجفيف'],
  'clima.fan': ['Ventilación', 'Fan', 'تهوية'],
  'clima.off': ['Apagado', 'Off', 'متوقف'],
  'clima.dentro': [
    '{m}  ·  {t} °C dentro',
    '{m}  ·  {t} °C inside',
    '{m}  ·  {t} °م في الداخل'
  ],
  'clima.bajar': ['Bajar temperatura', 'Lower temperature', 'خفض الحرارة'],
  'clima.subir': ['Subir temperatura', 'Raise temperature', 'رفع الحرارة'],
  'musica.reproduciendo': ['Reproduciendo', 'Playing', 'قيد التشغيل'],
  'musica.pausa': ['En pausa', 'Paused', 'متوقف مؤقتاً'],
  'musica.pausar': ['Pausar', 'Pause', 'إيقاف مؤقت'],
  'musica.reproducir': ['Reproducir', 'Play', 'تشغيل'],

  // Conversación
  'talk.idle': [
    'Toca abajo para hablar con Auré',
    'Tap below to talk to Auré',
    'المس في الأسفل للتحدث مع أوري'
  ],
  'talk.escucha': ['Te escucho', "I'm listening", 'أنا أستمع'],
  'talk.piensa': ['Pensando…', 'Thinking…', 'أفكّر…'],
  'atajo.titulo': ['Atajos de voz', 'Voice shortcuts', 'اختصارات صوتية'],
  'atajo.pista': [
    'Tus propias frases: «cuando diga modo peli, apaga la luz y enciende la tele». Responden al instante.',
    'Your own phrases: "when I say movie mode, turn off the light and turn on the TV". Instant replies.',
    'عباراتك الخاصة: «عندما أقول وضع الفيلم، أطفئ الضوء وشغّل التلفاز». استجابة فورية.'
  ],
  'atajo.nuevo': ['Nuevo atajo', 'New shortcut', 'اختصار جديد'],
  'atajo.frase': ['Cuando diga…', 'When I say…', 'عندما أقول…'],
  'atajo.fraseHint': [
    'modo peli, vamos a ver una película',
    "movie mode, let's watch a film",
    'وضع الفيلم'
  ],
  'atajo.ordenes': [
    'Haz esto (una orden por línea)',
    'Do this (one command per line)',
    'افعل هذا (أمر في كل سطر)'
  ],
  'atajo.ordenesHint': [
    'apaga la luz del dormitorio\nenciende la tele',
    'turn off the bedroom light\nturn on the TV',
    'أطفئ ضوء غرفة النوم\nشغّل التلفاز'
  ],
  'atajo.respuesta': [
    'Y contesta (opcional)',
    'And reply (optional)',
    'والرد (اختياري)'
  ],
  'atajo.respuestaHint': [
    'Que disfrutes la peli.',
    'Enjoy the movie.',
    'استمتع بالفيلم.'
  ],
  'atajo.guardar': ['Guardar atajo', 'Save shortcut', 'حفظ الاختصار'],
  'atajo.borrar': ['Borrar atajo', 'Delete shortcut', 'حذف الاختصار'],
  'atajo.falta': [
    'Escribe al menos una frase y una orden.',
    'Write at least one phrase and one command.',
    'اكتب عبارة وأمرًا على الأقل.'
  ],
  'aprender.oferta': [
    '¿Quieres que la próxima vez lo haga al instante?',
    'Want me to do this instantly next time?',
    'هل تريد أن أفعل ذلك فورًا في المرة القادمة؟'
  ],
  'aprender.guardar': ['Sí, guárdalo', 'Yes, save it', 'نعم، احفظه'],
  'aprender.hecho': [
    'Aprendido: la próxima vez irá al instante.',
    'Learned: next time it will be instant.',
    'تم التعلّم: في المرة القادمة سيكون فوريًا.'
  ],
  'talk.cancelar': ['Cancelar', 'Cancel', 'إلغاء'],
  'talk.cancelado': ['Cancelado.', 'Cancelled.', 'تم الإلغاء.'],
  'talk.habla': ['Auré está respondiendo', 'Auré is answering', 'أوري يجيب'],
  'talk.pregunta': ['¿En qué te ayudo?', 'How can I help?', 'كيف أساعدك؟'],
  'talk.hint': ['Habla con Auré…', 'Talk to Auré…', 'تحدّث مع أوري…'],
  'talk.enviar': ['Enviar', 'Send', 'إرسال'],
  'talk.hecho': ['Listo.', 'Done.', 'تم.'],
  'talk.verCompleto': ['Ver completo', 'See it all', 'عرض الكل'],
  'serv.conectarNotif': ['Conectar {s}', 'Connect {s}', 'ربط {s}'],
  'serv.conectarPide': [
    'Para seguir con tu petición',
    'To continue with your request',
    'لمتابعة طلبك'
  ],
  'serv.conectarTitulo': ['Conectar {s}', 'Connect {s}', 'ربط {s}'],
  'serv.conectarTexto': [
    'Para hacerlo por ti, Auré necesita acceso a tu cuenta de {s}.',
    'To do it for you, Auré needs access to your {s} account.',
    'ليقوم بذلك نيابةً عنك، يحتاج أوري إلى الوصول إلى حسابك في {s}.'
  ],
  'serv.conectarSeguro': [
    'Se abrirá {d} en el navegador. Comprueba el dominio antes de iniciar sesión. Auré nunca ve tu contraseña.',
    'We’ll open {d} in your browser. Check the domain before signing in. Auré never sees your password.',
    'سنفتح {d} في المتصفح. تحقّق من النطاق قبل تسجيل الدخول. لا ترى أوري كلمة مرورك.'
  ],
  'serv.ahoraNo': ['Ahora no', 'Not now', 'ليس الآن'],
  'serv.conectar': ['Conectar', 'Connect', 'ربط'],
  'serv.desconectar': ['Desconectar', 'Disconnect', 'فصل'],
  'serv.conectadoOk': ['{s} conectado ✓', '{s} connected ✓', 'تم ربط {s} ✓'],
  'serv.conectadoMal': [
    'No se ha podido conectar {s}',
    'Could not connect {s}',
    'تعذر ربط {s}'
  ],
  'serv.est.conectado': ['Conectado', 'Connected', 'متصل'],
  'serv.est.no_conectado': ['Sin conectar', 'Not connected', 'غير متصل'],
  'serv.est.caducado': [
    'Hay que volver a conectarlo',
    'Needs reconnecting',
    'يحتاج إلى إعادة الربط'
  ],
  'serv.titulo': ['Servicios', 'Services', 'الخدمات'],
  'serv.sub': [
    'Pedidos, gastos y límites',
    'Orders, spending and limits',
    'الطلبات والإنفاق والحدود'
  ],
  'serv.explica': [
    'Pide por voz o escribiendo: «pídeme un Cabify al aeropuerto», «pide la pizza de siempre». Antes de pagar, la confirmación aparece en los móviles y tablets autorizados.',
    'Ask by voice or text: "get me a Cabify to the airport", "order the usual pizza". Before paying, the confirmation appears on authorised phones and tablets.',
    'اطلب بالصوت أو بالكتابة. قبل الدفع، يظهر التأكيد على الهواتف والأجهزة اللوحية المصرّح لها.'
  ],
  'serv.pendiente': [
    'Pendiente de confirmar',
    'Waiting for confirmation',
    'بانتظار التأكيد'
  ],
  'serv.enMarcha': ['Pedidos en marcha', 'Active orders', 'طلبات جارية'],
  'serv.esteMes': ['Gastado este mes', 'Spent this month', 'المصروف هذا الشهر'],
  'serv.deTope': ['de {t}', 'of {t}', 'من {t}'],
  'serv.historial': ['Historial', 'History', 'السجل'],
  'serv.sinHistorial': [
    'Todavía no hay pedidos.',
    'No orders yet.',
    'لا توجد طلبات بعد.'
  ],
  'serv.limites': [
    'Límites y permisos',
    'Limits and permissions',
    'الحدود والأذونات'
  ],
  'serv.limitesExplica': [
    'Por debajo del límite de cada categoría, Auré lo aprueba sola. Por encima, pide confirmación con huella, Face ID o PIN.',
    'Below each category limit, Auré approves on its own. Above it, it asks for confirmation with fingerprint, Face ID or PIN.',
    'تحت حد كل فئة، يوافق أوري تلقائيًا. وفوقه يطلب التأكيد.'
  ],
  'serv.cat.transporte': ['Transporte', 'Transport', 'النقل'],
  'serv.cat.comida': ['Comida', 'Food', 'الطعام'],
  'serv.cat.supermercado': ['Supermercado', 'Groceries', 'البقالة'],
  'serv.cat.compras': ['Compras', 'Shopping', 'التسوق'],
  'serv.cat.otros': ['Otros', 'Other', 'أخرى'],
  'serv.menos': ['Bajar límite', 'Lower limit', 'خفض الحد'],
  'serv.mas': ['Subir límite', 'Raise limit', 'رفع الحد'],
  'serv.hasta': ['hasta {e}', 'up to {e}', 'حتى {e}'],
  'serv.siemprePreguntar': ['preguntar siempre', 'always ask', 'اسأل دائمًا'],
  'serv.topeMes': ['Tope al mes', 'Monthly cap', 'الحد الشهري'],
  'serv.sinTope': ['sin tope', 'no cap', 'بلا حد'],
  'serv.prohibidas': ['Nunca permitir:', 'Never allow:', 'لا تسمح أبدًا:'],
  'serv.sens.alcohol': ['Alcohol', 'Alcohol', 'الكحول'],
  'serv.sens.tabaco': ['Tabaco', 'Tobacco', 'التبغ'],
  'serv.sens.apuestas': ['Apuestas', 'Gambling', 'المراهنات'],
  'serv.sens.medicamentos': ['Medicamentos', 'Medicines', 'الأدوية'],
  'serv.sens.armas': ['Armas', 'Weapons', 'الأسلحة'],
  'serv.guardar': ['Guardar límites', 'Save limits', 'حفظ الحدود'],
  'serv.guardados': ['Límites guardados.', 'Limits saved.', 'تم حفظ الحدود.'],
  'serv.conectados': [
    'Servicios conectados',
    'Connected services',
    'الخدمات المتصلة'
  ],
  'serv.pronto': ['Próximamente', 'Coming soon', 'قريبًا'],
  'serv.seguridad': [
    'Las cuentas y los pagos los gestiona Haspeer de forma segura. Auré nunca guarda tarjetas: solo verás algo como «Visa ··1234».',
    'Accounts and payments are handled securely by Haspeer. Auré never stores cards: you will only see something like "Visa ··1234".',
    'تدير Haspeer الحسابات والمدفوعات بأمان. لا يحفظ أوري البطاقات أبدًا.'
  ],
  'serv.otrosPermisos': [
    'Otros permisos (puertas, accesos…)',
    'Other permissions (doors, access…)',
    'أذونات أخرى'
  ],
  'serv.origen': ['Origen', 'From', 'من'],
  'serv.destino': ['Destino', 'To', 'إلى'],
  'serv.hora': ['Hora', 'Time', 'الوقت'],
  'serv.proveedor': ['Servicio', 'Service', 'الخدمة'],
  'serv.pago': ['Pago', 'Payment', 'الدفع'],
  'serv.modificar': ['Modificar', 'Change', 'تعديل'],
  'serv.confirmadoPor': ['Confirmado por {q}', 'Confirmed by {q}', 'أكده {q}'],
  'serv.canceladoPor': ['Cancelado por {q}', 'Cancelled by {q}', 'ألغاه {q}'],
  'serv.autoAprobado': [
    'Aprobado dentro del límite: {t} ({i})',
    'Approved within the limit: {t} ({i})',
    'تمت الموافقة ضمن الحد: {t} ({i})'
  ],
  'serv.estado.buscando': ['Buscando', 'Searching', 'جارٍ البحث'],
  'serv.estado.confirmado': ['Confirmado', 'Confirmed', 'مؤكد'],
  'serv.estado.en_camino': ['En camino', 'On the way', 'في الطريق'],
  'serv.estado.cerca': ['Muy cerca', 'Almost there', 'قريب جدًا'],
  'serv.estado.llegado': ['En la puerta', 'At the door', 'عند الباب'],
  'talk.lento': [
    'Lo siento, no lo he conseguido a tiempo. ¿Me lo dices con otras palabras?',
    "Sorry, I couldn't do it in time. Could you say it another way?",
    'عذرًا، لم أتمكن من ذلك في الوقت المناسب. هل تقولها بطريقة أخرى؟'
  ],
  'version.titulo': ['Auré {v}', 'Auré {v}', 'أوري {v}'],
  'version.sub': ['Versión instalada', 'Installed version', 'الإصدار المثبت'],
  'version.buscar': ['Buscar', 'Check', 'بحث'],
  'version.ultima': [
    'Tienes la última versión',
    'You have the latest version',
    'لديك أحدث إصدار'
  ],
  'version.error': [
    'No he podido comprobarlo (¿sin internet?)',
    "Couldn't check (no internet?)",
    'تعذر التحقق'
  ],
  'mando.canal': ['Canal', 'Channel', 'القناة'],
  'mando.canalMas': ['Canal siguiente', 'Next channel', 'القناة التالية'],
  'mando.canalMenos': ['Canal anterior', 'Previous channel', 'القناة السابقة'],
  'mando.numeros': ['Teclado numérico', 'Number pad', 'لوحة الأرقام'],
  'mando.guia': ['Guía', 'Guide', 'الدليل'],
  'mando.verTele': ['Ver la tele', 'Watch TV', 'مشاهدة التلفاز'],
  'act.descargando': [
    'Descargando la versión nueva… {p} %',
    'Downloading the new version… {p}%',
    'جارٍ تنزيل الإصدار الجديد… {p}٪'
  ],
  'mando.titulo': ['Mando', 'Remote', 'جهاز التحكم'],
  'mando.tele': ['Televisión', 'TV', 'التلفاز'],
  'mando.sinTele': [
    'No hay ninguna tele con mando en la casa.',
    'There is no TV with a remote in this home.',
    'لا يوجد تلفاز بجهاز تحكم في المنزل.'
  ],
  'mando.apagada': ['Apagada', 'Off', 'مطفأ'],
  'mando.encendida': ['Encendida', 'On', 'يعمل'],
  'mando.ahora': ['Ahora: {app}', 'Now: {app}', 'الآن: {app}'],
  'mando.apagar': ['Apagar la tele', 'Turn the TV off', 'إطفاء التلفاز'],
  'mando.encender': ['Encender la tele', 'Turn the TV on', 'تشغيل التلفاز'],
  'mando.atras': ['Atrás', 'Back', 'رجوع'],
  'mando.inicio': ['Inicio', 'Home', 'الرئيسية'],
  'mando.pausa': ['Pausa / continuar', 'Pause / play', 'إيقاف / تشغيل'],
  'mando.escribir': [
    'Escribir en la tele',
    'Type on the TV',
    'اكتب على التلفاز'
  ],
  'mando.escribirHint': [
    'Por ejemplo: Narcos',
    'For example: Narcos',
    'مثلاً: Narcos'
  ],
  'mando.enviar': ['Enviar', 'Send', 'إرسال'],
  'mando.bajar': ['Bajar volumen', 'Volume down', 'خفض الصوت'],
  'mando.subir': ['Subir volumen', 'Volume up', 'رفع الصوت'],
  'mando.silencio': ['Silenciar', 'Mute', 'كتم'],
  'mando.volumen': ['Volumen', 'Volume', 'الصوت'],
  'mando.tactil': [
    'Panel táctil: desliza para moverte, toca el centro para aceptar',
    'Touchpad: swipe to move, tap the centre to select',
    'لوحة اللمس: اسحب للتنقل، والمس المنتصف للاختيار'
  ],
  'tarjeta.hoy': ['Hoy', 'Today', 'اليوم'],
  'tarjeta.sinPlanes': [
    'No tienes nada apuntado para hoy.',
    'Nothing planned for today.',
    'لا شيء مخطط لليوم.'
  ],
  'tarjeta.todoElDia': ['Todo el día', 'All day', 'طوال اليوم'],
  'tarjeta.verLista': ['Ver la lista', 'Open the list', 'عرض القائمة'],
  'inicio.paraTi': ['Para ti ahora', 'For you now', 'لك الآن'],
  'talk.hechoVarias': [
    'Hecho, las {n} cosas.',
    'Done, all {n} things.',
    'تم، كل الأشياء الـ{n}.'
  ],
  'costumbre.oferta': [
    'Sueles decirme «{o}» sobre las {h}. ¿Quieres que lo haga yo sola cada día?',
    'You usually tell me "{o}" around {h}. Shall I do it myself every day?',
    'عادةً ما تقول لي «{o}» حوالي {h}. هل أفعل ذلك بنفسي كل يوم؟'
  ],
  'costumbre.si': ['Sí, hazlo', 'Yes, do it', 'نعم'],
  'costumbre.cadaDia': ['Cada día a las', 'Every day at', 'كل يوم في'],
  'costumbre.hecha': [
    'Hecho. Lo haré cada día a las {h}.',
    "Done. I'll do it every day at {h}.",
    'تم. سأفعل ذلك كل يوم في {h}.'
  ],
  'costumbre.deNada': ['De nada.', "You're welcome.", 'على الرحب والسعة.'],
  'compra.titulo': ['Lista de la compra', 'Shopping list', 'قائمة التسوق'],
  'compra.limpiar': ['Quitar lo comprado', 'Clear bought', 'إزالة ما تم شراؤه'],
  'compra.ayuda': [
    'Dile a Auré «añade leche a la lista» o escríbelo aquí. Toca para tachar; desliza para borrar.',
    'Tell Auré "add milk to the list" or type it here. Tap to tick; swipe to delete.',
    'قل لأوري «أضف الحليب إلى القائمة» أو اكتبه هنا. المس للشطب؛ اسحب للحذف.'
  ],
  'compra.vacia': [
    'La lista está vacía.',
    'The list is empty.',
    'القائمة فارغة.'
  ],
  'compra.hint': [
    'Añadir… (leche, pan y huevos)',
    'Add… (milk, bread and eggs)',
    'أضف…'
  ],
  'compra.anadir': ['Añadir', 'Add', 'إضافة'],
  'pers.netflix': [
    'Tu perfil de Netflix',
    'Your Netflix profile',
    'ملفك في Netflix'
  ],
  'pers.netflixPreguntar': ['Que me pregunte', 'Ask me', 'اسألني'],
  'pers.netflixN': [
    'Perfil {n} (contando desde arriba)',
    'Profile {n} (counting from the top)',
    'الملف {n} (من الأعلى)'
  ],
  'pers.netflixAyuda': [
    'Cuando digas «pon Netflix» desde este móvil, Auré entrará directamente en tu perfil.',
    'When you say "put Netflix on" from this phone, Auré will go straight to your profile.',
    'عندما تقول «شغّل Netflix» من هذا الهاتف، سيدخل أوري إلى ملفك مباشرة.'
  ],
  'pers.conversacion': [
    'Modo conversación',
    'Conversation mode',
    'وضع المحادثة'
  ],
  'pers.conversacionSub': [
    'Tras responder, sigue escuchando unos segundos',
    'After answering, keeps listening for a few seconds',
    'بعد الرد، تواصل الاستماع لبضع ثوانٍ'
  ],
  'pers.sonido': [
    'Confirmar con un sonido',
    'Confirm with a sound',
    'التأكيد بصوت'
  ],
  'pers.sonidoSub': [
    'Las órdenes sencillas, con un pitido en vez de una frase',
    'Simple commands get a chime instead of a sentence',
    'الأوامر البسيطة بنغمة بدل جملة'
  ],
  'nav.funciones': ['Funciones', 'Functions', 'الوظائف'],
  'talk.sinRespuesta': [
    'No tengo respuesta ahora mismo.',
    "I don't have an answer right now.",
    'ليس لديّ ردّ الآن.'
  ],
  'talk.error': [
    'No he podido hablar con la casa.',
    "I couldn't talk to your home.",
    'لم أتمكن من التحدث مع المنزل.'
  ],
  'talk.s1': [
    '¿Qué luces están encendidas?',
    'Which lights are on?',
    'ما الأضواء المضاءة؟'
  ],
  'talk.s2': [
    'Apaga todas las luces',
    'Turn off all the lights',
    'أطفئ جميع الأضواء'
  ],
  'talk.s3': [
    'Enciende todas las luces',
    'Turn on all the lights',
    'أضئ جميع الأضواء'
  ],
  'talk.s4': [
    '¿Qué temperatura hace dentro?',
    "What's the temperature inside?",
    'كم درجة الحرارة في الداخل؟'
  ],

  'disp.deslizar': [
    'Desliza sobre la tarjeta para regular',
    'Slide across the card to dim',
    'مرّر على البطاقة لضبط الإضاءة'
  ],
  'esc.vista': [
    'Así quedará tu casa',
    'This is how your home will look',
    'هكذا سيبدو منزلك'
  ],
  'esc.activar': ['Activar escena', 'Activate scene', 'تفعيل المشهد'],
  'esc.activada': ['{n} activada', '{n} activated', 'تم تفعيل {n}'],
  'esc.mantener': [
    'Mantén pulsada una escena para ver cómo quedará la casa.',
    'Long-press a scene to preview your home.',
    'اضغط مطولاً على مشهد لمعاينة منزلك.'
  ],
  'talk.historial': ['Conversación', 'Conversation', 'المحادثة'],
  'talk.cambios': ['Lo que ha cambiado', 'What changed', 'ما الذي تغيّر'],
  'talk.vacio': [
    'Aún no habéis hablado.',
    'You haven\'t talked yet.',
    'لم تتحدثا بعد.'
  ],
  'tu': ['Tú', 'You', 'أنت'],
  'pref.noche': ['Modo noche', 'Night mode', 'الوضع الليلي'],
  'pref.nocheSub': [
    'De 23:00 a 7:00 la pantalla se atenúa sin cambiar los colores',
    'From 11 pm to 7 am the screen dims without changing colours',
    'من 11 مساءً إلى 7 صباحاً تخفت الشاشة دون تغيير الألوان'
  ],
  'pref.brilloNoche': [
    'Brillo por la noche',
    'Night brightness',
    'السطوع ليلاً'
  ],
  'pref.acento': ['Estilo', 'Style', 'النمط'],
  'acento.champan': ['Oro champán', 'Champagne gold', 'ذهبي شمبانيا'],
  'acento.bronce': ['Bronce', 'Bronze', 'برونزي'],
  'acento.perla': ['Perla', 'Pearl', 'لؤلؤي'],
  'acento.esmeralda': ['Esmeralda', 'Emerald', 'زمردي'],
  'acento.azul': ['Azul noche', 'Midnight blue', 'أزرق ليلي'],
  'bien.1t': ['Esta es tu casa.', 'This is your home.', 'هذا منزلك.'],
  'bien.1d': [
    'Auré ya la conoce: sus luces, sus estancias y cómo la vivís.',
    'Auré already knows it: its lights, its rooms and how you live in it.',
    'أوري يعرفه بالفعل: إضاءته وغرفه وطريقة عيشكم فيه.'
  ],
  'bien.2t': [
    'Háblale como a una persona.',
    'Talk to it like a person.',
    'تحدّث إليه كما تتحدث إلى شخص.'
  ],
  'bien.2d': [
    '«Modo cena», «llego en diez minutos» o «¿viene alguien mañana?». Ella se encarga.',
    '"Dinner mode", "I\'ll be home in ten minutes" or "is anyone coming tomorrow?". It takes care of it.',
    '«وضع العشاء»، «سأصل خلال عشر دقائق» أو «هل سيأتي أحد غداً؟». وهو يتولى الأمر.'
  ],
  'bien.3t': [
    'Todo está a mano.',
    'Everything is within reach.',
    'كل شيء في متناول يدك.'
  ],
  'bien.3d': [
    'Inicio resume la vivienda, Auré está siempre en el centro y Casa reúne habitaciones y escenas. Puedes volver a la navegación clásica desde Ajustes.',
    'Home summarises your property, Auré is always in the centre, and Home controls brings rooms and scenes together. You can return to classic navigation from Settings.',
    'تلخّص الرئيسية منزلك، وتبقى أوري دائمًا في الوسط، ويجمع المنزل الغرف والمشاهد. يمكنك العودة إلى التنقل الكلاسيكي من الإعدادات.'
  ],
  'bien.siguiente': ['Siguiente', 'Next', 'التالي'],
  'bien.empezar': ['Empezar', 'Get started', 'ابدأ'],
  'bien.saltar': ['Saltar', 'Skip', 'تخطّي'],
  'voz.noDisponible': [
    'Hablar por el micrófono está disponible en el móvil. Aquí puedes escribirle.',
    'Talking by microphone is available on mobile. Here you can type.',
    'التحدث عبر الميكروفون متاح على الهاتف. هنا يمكنك الكتابة.'
  ],
  'voz.escuchando': [
    'Te escucho… habla cuando quieras',
    'I\'m listening… speak whenever you like',
    'أنا أستمع… تحدّث متى شئت'
  ],
  'voz.tocar': [
    'Toca la luz para hablar',
    'Touch the light to talk',
    'المس الضوء للتحدث'
  ],
  'voz.microfono': ['Hablar', 'Speak', 'تحدّث'],
  'alerta.agua': [
    'Hay agua en {n}. Revísalo cuanto antes.',
    'Water detected at {n}. Please check it soon.',
    'تم اكتشاف ماء في {n}. يرجى التحقق قريباً.'
  ],
  'alerta.humo': [
    'Detectado humo en {n}.',
    'Smoke detected at {n}.',
    'تم اكتشاف دخان في {n}.'
  ],
  'alerta.gas': [
    'Detectado gas en {n}. Ventila y sal de la estancia.',
    'Gas detected at {n}. Ventilate and leave the room.',
    'تم اكتشاف غاز في {n}. قم بالتهوية واخرج من الغرفة.'
  ],
  'noche.ok': [
    'Todo cerrado y en orden. Que descanses.',
    'Everything is closed and in order. Sleep well.',
    'كل شيء مغلق ومنظّم. نوماً هانئاً.'
  ],
  'noche.abierto': [
    'Antes de dormir: sigue abierto {lista}.',
    'Before you sleep: {lista} is still open.',
    'قبل النوم: ما زال {lista} مفتوحاً.'
  ],
  'auto.titulo': [
    'Automatismos de la casa',
    'Home automations',
    'أتمتة المنزل'
  ],
  'auto.llegada': [
    'Llegada automática',
    'Automatic arrival',
    'الوصول التلقائي'
  ],
  'auto.llegadaSub': [
    'Al llegar alguien de noche, la casa enciende tu bienvenida. Usa la app de Home Assistant en el móvil de cada persona.',
    'When someone arrives after dark, the home switches on your welcome. Uses the Home Assistant app on each person\'s phone.',
    'عند وصول أحد ليلاً يُشغّل المنزل الترحيب. يستخدم تطبيق Home Assistant على هاتف كل شخص.'
  ],
  'auto.vacaciones': ['Modo vacaciones', 'Holiday mode', 'وضع العطلة'],
  'auto.vacacionesSub': [
    'Enciende y apaga luces a horas naturales para que parezca que hay alguien.',
    'Switches lights on and off at natural times so it looks like someone is home.',
    'يشغّل الأضواء ويطفئها في أوقات طبيعية ليبدو أن أحداً في المنزل.'
  ],
  'auto.activado': ['{n} activado', '{n} on', 'تم تفعيل {n}'],
  'auto.desactivado': ['{n} desactivado', '{n} off', 'تم إيقاف {n}'],
  'auto.error': [
    'No he podido guardar la automatización.',
    'I couldn\'t save the automation.',
    'تعذّر حفظ الأتمتة.'
  ],
  'auto.sinPersonas': [
    'No hay personas configuradas en Home Assistant.',
    'There are no people set up in Home Assistant.',
    'لا يوجد أشخاص معرّفون في Home Assistant.'
  ],
  'auto.sinLuces': [
    'No hay luces en esta casa.',
    'There are no lights in this home.',
    'لا توجد أضواء في هذا المنزل.'
  ],
  'pref.voz': ['Responder en voz alta', 'Answer out loud', 'الرد بصوت عالٍ'],
  'pref.vozSub': [
    'Cuando le hablas, Auré te contesta con su voz',
    'When you speak to Auré, it answers with its voice',
    'عندما تتحدث إلى أوري يجيبك بصوته'
  ],
  'modo.titulo': [
    '¿Cómo se va a usar este dispositivo?',
    'How will this device be used?',
    'كيف سيُستخدم هذا الجهاز؟'
  ],
  'modo.sub': [
    'Auré se adapta a cada pantalla de la casa.',
    'Auré adapts to every screen in the home.',
    'يتكيّف أوري مع كل شاشة في المنزل.'
  ],
  'modo.movil': ['Mi móvil', 'My phone', 'هاتفي'],
  'modo.movilSub': [
    'Lista para hablar, dentro y fuera de casa.',
    'Ready to talk, at home and away.',
    'جاهز للحديث داخل المنزل وخارجه.'
  ],
  'modo.tablet': ['Mi tablet', 'My tablet', 'جهازي اللوحي'],
  'modo.tabletSub': [
    'El panel de la casa, con tu perfil.',
    'The home panel, with your profile.',
    'لوحة المنزل بملفك الشخصي.'
  ],
  'modo.pared': ['Pantalla de pared', 'Wall screen', 'شاشة جدارية'],
  'modo.paredSub': [
    'Siempre encendida, en reposo y ligada a una estancia.',
    'Always on, resting and tied to one room.',
    'تعمل دائماً، في وضع الاستراحة ومرتبطة بغرفة.'
  ],
  'modo.donde': [
    '¿En qué estancia está?',
    'Which room is it in?',
    'في أي غرفة توجد؟'
  ],
  'modo.sinAreas': [
    'Crea las estancias en Home Assistant (Configuración → Áreas) para poder elegirla.',
    'Create rooms in Home Assistant (Settings → Areas) to choose one.',
    'أنشئ الغرف في Home Assistant (الإعدادات ← المناطق) لاختيار واحدة.'
  ],
  'modo.listo': ['Listo', 'Done', 'تم'],
  'modo.cambiar': [
    'Puedes cambiarlo cuando quieras en Ajustes.',
    'You can change this anytime in Settings.',
    'يمكنك تغييره متى شئت من الإعدادات.'
  ],
  'modo.ajuste': ['Este dispositivo', 'This device', 'هذا الجهاز'],
  'modo.reposoTablet': [
    'Reposo en esta tablet',
    'Rest mode on this tablet',
    'وضع الاستراحة لهذا الجهاز'
  ],
  'modo.activado': ['Activado', 'On', 'مفعّل'],
  'modo.desactivado': ['Desactivado', 'Off', 'متوقف'],
  'modo.estaEstancia': [
    'Lo que hay en esta estancia',
    'What is in this room',
    'ما في هذه الغرفة'
  ],
  'perm.notif': [
    'Auré necesita tu permiso',
    'Auré needs your permission',
    'أوري يحتاج إذنك'
  ],
  'perm.pide': [
    'Auré te pide permiso',
    'Auré is asking for permission',
    'أوري يطلب إذنك'
  ],
  'perm.seguro': [
    'Se confirmará con tu huella, Face ID o PIN.',
    'You will confirm with your fingerprint, Face ID or PIN.',
    'سيتم التأكيد ببصمتك أو Face ID أو الرمز.'
  ],
  'perm.siempre': [
    'Permitir siempre esta acción',
    'Always allow this action',
    'السماح دائماً بهذا الإجراء'
  ],
  'perm.permitir': ['Confirmar', 'Confirm', 'تأكيد'],
  'perm.rechazar': ['Cancelar', 'Cancel', 'إلغاء'],
  'perm.mas': [
    '{n} peticiones más esperando',
    '{n} more requests waiting',
    '{n} طلبات أخرى بانتظارك'
  ],
  'perm.titulo': ['Permisos de Auré', 'Auré permissions', 'أذونات أوري'],
  'perm.sub': [
    'Lo que has permitido o rechazado',
    'What you have allowed or declined',
    'ما سمحت به أو رفضته'
  ],
  'perm.explica': [
    'Antes de comprar, pagar, abrir una puerta o usar un servicio nuevo, Auré te pide permiso aquí.',
    'Before buying, paying, opening a door or using a new service, Auré asks for your permission here.',
    'قبل الشراء أو الدفع أو فتح باب أو استخدام خدمة جديدة، يطلب أوري إذنك هنا.'
  ],
  'perm.permitidos': [
    '{n} acciones permitidas siempre',
    '{n} actions always allowed',
    '{n} إجراءات مسموح بها دائماً'
  ],
  'perm.olvidar': ['Volver a preguntar', 'Ask again', 'اسأل مجدداً'],
  'perm.vacio': [
    'Todavía no hay peticiones.',
    'No requests yet.',
    'لا توجد طلبات بعد.'
  ],
  'perm.aprobado': ['Permitido', 'Allowed', 'مسموح'],
  'perm.rechazado': ['Rechazado', 'Declined', 'مرفوض'],
  'perm.auto': ['automático', 'automatic', 'تلقائي'],
  // Preferencias
  'pref.perfil': ['Perfil', 'Profile', 'الملف الشخصي'],
  'pref.quien': [
    '¿Quién usa este dispositivo?',
    'Who uses this device?',
    'من يستخدم هذا الجهاز؟'
  ],
  'pref.temp': [
    'Temperatura favorita',
    'Favourite temperature',
    'الحرارة المفضّلة'
  ],
  'pref.tono': ['Tono de luz', 'Light tone', 'لون الإضاءة'],
  'pref.calida': ['Cálida', 'Warm', 'دافئ'],
  'pref.neutra': ['Neutra', 'Neutral', 'محايد'],
  'pref.fria': ['Fría', 'Cool', 'بارد'],
  'pref.brillo': ['Brillo de bienvenida', 'Welcome brightness', 'سطوع الترحيب'],
  'pref.idioma': ['Idioma', 'Language', 'اللغة'],
  'pref.invitado': ['Modo invitado', 'Guest mode', 'وضع الضيف'],
  'pref.invitadoSub': [
    'Oculta los ajustes y la creación de escenas',
    'Hides settings and scene creation',
    'يخفي الإعدادات وإنشاء المشاهد',
  ],
  'pref.rol': ['Rol', 'Role', 'الدور'],
  'rol.propietario': ['Propietario', 'Owner', 'المالك'],
  'rol.familia': ['Familia', 'Family', 'العائلة'],
  'rol.invitado': ['Invitado', 'Guest', 'ضيف'],
  'pref.aplicar': [
    'Aplicar mi ambiente ahora',
    'Apply my ambience now',
    'طبّق أجوائي الآن'
  ],
  'pref.aplicada': [
    'Tu ambiente está listo.',
    'Your ambience is ready.',
    'أجواؤك جاهزة.'
  ],

  // Conexión
  'conectar.fuera': [
    'Dirección fuera de casa',
    'Address when away',
    'العنوان خارج المنزل'
  ],
  'conectar.fueraAyuda': [
    'Tailscale activo, Nabu Casa o tu dominio. Auré la usa sola cuando sales.',
    'Active Tailscale, Nabu Casa or your domain. Auré switches to it when you leave.',
    'Tailscale النشط أو Nabu Casa أو نطاقك. يستخدمه أوري تلقائيًا عند خروجك.'
  ],
  'conectar.anadirFuera': [
    '+ Añadir dirección para fuera de casa',
    '+ Add an address for when you are away',
    '+ أضف عنوانًا لخارج المنزل'
  ],
  'conectar.usuario': ['Usuario', 'Username', 'اسم المستخدم'],
  'conectar.clave': ['Contraseña', 'Password', 'كلمة المرور'],
  'conectar.usarToken': [
    'Usar un token de acceso',
    'Use an access token',
    'استخدم رمز وصول'
  ],
  'conectar.usarUsuario': [
    'Entrar con usuario y contraseña',
    'Sign in with username and password',
    'الدخول باسم المستخدم وكلمة المرور'
  ],
  'conectar.ayudaUsuario': [
    'Usa el mismo usuario y contraseña de tu casa (Home Assistant).',
    'Use the same username and password as your home (Home Assistant).',
    'استخدم اسم المستخدم وكلمة المرور نفسيهما لمنزلك (Home Assistant).'
  ],
  'conectar.faltanUsuario': [
    'Escribe tu usuario y tu contraseña.',
    'Enter your username and password.',
    'أدخل اسم المستخدم وكلمة المرور.'
  ],
  'conectar.malUsuario': [
    'Usuario o contraseña incorrectos.',
    'Wrong username or password.',
    'اسم المستخدم أو كلمة المرور غير صحيحة.'
  ],
  'conectar.mfa': [
    'Tu usuario tiene verificación en dos pasos: entra con un token de acceso.',
    'Your account uses two-step verification: sign in with an access token.',
    'حسابك يستخدم التحقق بخطوتين: ادخل برمز وصول.'
  ],
  'conectar.direccionInsegura': [
    'Usa HTTPS o una dirección local de la casa. Auré no enviará credenciales por una conexión externa sin cifrar.',
    'Use HTTPS or a local home address. Auré will not send credentials over an unencrypted external connection.',
    'استخدم HTTPS أو عنوانًا محليًا للمنزل. لن ترسل أوري بيانات الدخول عبر اتصال خارجي غير مشفر.'
  ],
  'conectar.fueraInsegura': [
    'La dirección para fuera de casa debe usar HTTPS o una IP de Tailscale.',
    'The address used away from home must use HTTPS or a Tailscale IP.',
    'يجب أن يستخدم عنوان الوصول من خارج المنزل HTTPS أو عنوان IP من Tailscale.'
  ],
  'qr.escanear': ['Escanear código QR', 'Scan QR code', 'امسح رمز QR'],
  'qr.apunta': [
    'Apunta al código que aparece en el otro móvil o tablet de la casa.',
    'Point at the code shown on the other phone or tablet in the home.',
    'وجّه الكاميرا إلى الرمز الظاهر على الهاتف أو اللوحة الأخرى في المنزل.'
  ],
  'qr.noValido': [
    'Ese código no es de Auré.',
    'That code is not an Auré code.',
    'هذا الرمز ليس من أوري.'
  ],
  'qr.otroMovil': [
    'Conectar otro móvil',
    'Connect another phone',
    'ربط هاتف آخر'
  ],
  'qr.otroMovilSub': [
    'Enséñale este código y entra con su usuario',
    'Show this code and sign in with their user',
    'اعرض هذا الرمز وادخل بحسابه'
  ],
  'qr.explica': [
    'Escanéalo desde la app del otro móvil. Solo lleva las direcciones de la casa: cada persona entra con su usuario.',
    "Scan it from the other phone's app. It only holds the home addresses: everyone signs in with their own user.",
    'امسحه من تطبيق الهاتف الآخر. يحتوي فقط على عناوين المنزل: كل شخص يدخل بحسابه.'
  ],
  'qr.sinFuera': [
    'Añade la dirección de fuera de casa en Ajustes para que también funcione fuera.',
    'Add the away address in Settings so it also works outside.',
    'أضف العنوان الخارجي في الإعدادات ليعمل خارج المنزل أيضًا.'
  ],
  'dir.titulo': ['Direcciones de la casa', 'Home addresses', 'عناوين المنزل'],
  'dir.sinFuera': [
    'Solo dentro de casa · toca para añadir la de fuera',
    'Home only · tap to add the away address',
    'داخل المنزل فقط · المس لإضافة العنوان الخارجي'
  ],
  'dir.usandoCasa': [
    'Conectada dentro de casa',
    'Connected at home',
    'متصل داخل المنزل'
  ],
  'dir.usandoFuera': [
    'Conectada desde fuera de casa',
    'Connected from outside',
    'متصل من خارج المنزل'
  ],
  'dir.guardadas': [
    'Direcciones guardadas.',
    'Addresses saved.',
    'تم حفظ العناوين.'
  ],

  // Actualizaciones
  'act.titulo': [
    'Nueva versión de Auré',
    'New version of Auré',
    'إصدار جديد من أوري'
  ],
  'act.texto': [
    'Hay una versión nueva ({v}). Descárgala e instálala: se pone encima y no pierdes nada.',
    "There's a new version ({v}). Download and install it: it updates in place and you keep everything.",
    'يتوفر إصدار جديد ({v}). نزّله وثبّته: يُحدَّث دون أن تفقد شيئًا.'
  ],
  'act.descargar': ['Descargar', 'Download', 'تنزيل'],
  'act.luego': ['Más tarde', 'Later', 'لاحقًا'],

  // Widget y pulsar para hablar
  'widget.hablar': ['Hablar', 'Talk', 'تحدّث'],
  'widget.llego': ['Llego a casa', "I'm home", 'وصلت'],
  'widget.noches': ['Buenas noches', 'Good night', 'تصبح على خير'],
  'pulsar.escucho': ['Te escucho…', "I'm listening…", 'أسمعك…'],
  'pulsar.suelta': [
    'Habla y suelta para enviar',
    'Speak, then let go to send',
    'تحدّث ثم اترك للإرسال'
  ],

  // Personalizar
  'pers.titulo': ['Personalizar', 'Personalise', 'التخصيص'],
  'pers.tuNombre': ['Cómo te llama', 'What it calls you', 'كيف يناديك'],
  'pers.sinNombre': ['Sin nombre', 'No name', 'بلا اسم'],
  'pers.tuNombreAyuda': [
    'Así te saludará Auré. Déjalo vacío para usar tu nombre de la casa.',
    'This is how Auré will greet you. Leave it empty to use your home name.',
    'هكذا سيحييك أوري. اتركه فارغًا لاستخدام اسمك في المنزل.'
  ],
  'pers.suNombre': [
    'Nombre de la asistente',
    "Assistant's name",
    'اسم المساعدة'
  ],
  'pers.suNombreAyuda': [
    'Cómo se llama en la app. Para despertarla en voz alta, elige abajo su palabra.',
    'Her name in the app. To wake her by voice, choose her word below.',
    'اسمها في التطبيق. لإيقاظها بالصوت، اختر كلمتها أدناه.'
  ],
  'pers.palabra': ['Palabra para despertarla', 'Wake word', 'كلمة التنبيه'],
  'pers.palabraSub': [
    'La que escuchan los micrófonos de la casa',
    'The one the home microphones listen for',
    'التي تسمعها ميكروفونات المنزل'
  ],
  'pers.voz': ['Su voz', 'Her voice', 'صوتها'],
  'pers.vozDefecto': [
    'Voz de este móvil',
    "This phone's voice",
    'صوت هذا الهاتف'
  ],
  'pers.vozPropia': ['Voz elegida', 'Chosen voice', 'الصوت المختار'],
  'pers.vozAyuda': [
    'Toca una voz para escucharla. Es la voz con la que te contesta en este móvil.',
    'Tap a voice to hear it. It is the voice she answers with on this phone.',
    'المس صوتًا لسماعه. هو الصوت الذي تجيبك به على هذا الهاتف.'
  ],
  'pers.vozN': ['Voz', 'Voice', 'صوت'],
  'pers.internet': ['con internet', 'online', 'عبر الإنترنت'],
  'pers.tono': ['Tono', 'Pitch', 'طبقة الصوت'],
  'pers.grave': ['más grave', 'deeper', 'أعمق'],
  'pers.aguda': ['más aguda', 'higher', 'أعلى'],
  'pers.normal': ['normal', 'normal', 'عادي'],
  'pers.velocidad': ['Velocidad', 'Speed', 'السرعة'],
  'pers.pausada': ['más pausada', 'slower', 'أبطأ'],
  'pers.rapida': ['más rápida', 'faster', 'أسرع'],
  'pers.probar': [
    'Escuchar cómo suena',
    'Hear how it sounds',
    'استمع إلى الصوت'
  ],
  'voz.prueba': [
    'Hola, soy Auré. Tu casa, en buenas manos.',
    "Hello, I'm Auré. Your home, in good hands.",
    'مرحبًا، أنا أوري. منزلك في أيدٍ أمينة.'
  ],
  'region.es': ['España', 'Spain', 'إسبانيا'],
  'region.mx': ['México', 'Mexico', 'المكسيك'],
  'region.us': ['EE. UU.', 'US', 'الولايات المتحدة'],
  'region.gb': ['Reino Unido', 'UK', 'المملكة المتحدة'],
  'region.ae': ['Emiratos', 'UAE', 'الإمارات'],
  'region.sa': ['Arabia Saudí', 'Saudi Arabia', 'السعودية'],
  'region.eg': ['Egipto', 'Egypt', 'مصر'],
  'palabra.noDisponible': [
    'Los micrófonos no dejan cambiar la palabra desde aquí.',
    "The microphones don't allow changing the word from here.",
    'لا تسمح الميكروفونات بتغيير الكلمة من هنا.'
  ],
  'palabra.ayuda': [
    'Se cambia en los {n} micrófonos de la casa.',
    'It changes on the {n} microphones in the home.',
    'تتغير في ميكروفونات المنزل الـ{n}.'
  ],
  'palabra.hecho': [
    'Ahora despierta con «{p}».',
    'Now she wakes up with "{p}".',
    'الآن تستيقظ عند «{p}».'
  ],
  'palabra.error': [
    'No he podido cambiar todos los micrófonos.',
    "I couldn't change every microphone.",
    'تعذّر تغيير كل الميكروفونات.'
  ],
  'palabra.propia': [
    '¿Quieres una palabra propia, como «Oye Auré»? Se entrena aparte una sola vez y luego aparece aquí.',
    'Want your own word, like "Hey Auré"? It is trained once separately and then shows up here.',
    'تريد كلمة خاصة مثل «يا أوري»؟ تُدرَّب مرة واحدة ثم تظهر هنا.'
  ],

  // Llegadas, personas
  'auto.saludo': [
    'Saludar al llegar',
    'Greet on arrival',
    'الترحيب عند الوصول'
  ],
  'auto.saludoSub': [
    'Auré da la bienvenida por su nombre a quien llega a casa',
    'Auré welcomes each person home by name',
    'يرحّب أوري بكل شخص يصل باسمه'
  ],
  'auto.saludoMensaje': [
    "Hola, {{ trigger.to_state.name.split(' ')[0] }}. Bienvenido a casa.",
    "Hi, {{ trigger.to_state.name.split(' ')[0] }}. Welcome home.",
    "أهلًا {{ trigger.to_state.name.split(' ')[0] }}، مرحبًا بك في المنزل."
  ],
  'auto.sinMicros': [
    'No hay puntos de voz con altavoz en la casa.',
    'There are no voice points with a speaker in the home.',
    'لا توجد نقاط صوت بمكبر في المنزل.'
  ],
  'casa.dentro': ['{n} en casa', '{n} at home', '{n} في المنزل'],
  'casa.nadie': ['No hay nadie en casa', 'Nobody is home', 'لا أحد في المنزل'],
  'casa.enCasa': ['En casa', 'Home', 'في المنزل'],
  'casa.fuera': ['Fuera', 'Away', 'خارج المنزل'],

  // Música y cámaras
  'musica.titulo': ['Música', 'Music', 'الموسيقى'],
  'musica.pista': [
    'También puedes decir: «Auré, pon música en el salón».',
    'You can also say: "Auré, play music in the living room".',
    'يمكنك أيضًا قول: «أوري، شغّل الموسيقى في الصالة».'
  ],
  'musica.ninguno': [
    'No hay altavoces conectados a la casa.',
    'There are no speakers connected to the home.',
    'لا توجد مكبرات صوت متصلة بالمنزل.'
  ],
  'musica.sonando': ['Sonando', 'Playing', 'قيد التشغيل'],
  'musica.enPausa': ['En pausa', 'Paused', 'متوقف مؤقتًا'],
  'musica.apagado': ['Apagado', 'Off', 'مطفأ'],
  'musica.siguiente': ['Siguiente', 'Next', 'التالي'],
  'camaras.titulo': ['Cámaras', 'Cameras', 'الكاميرات'],
  'camaras.ninguna': [
    'No hay cámaras en la casa.',
    'There are no cameras in the home.',
    'لا توجد كاميرات في المنزل.'
  ],
  'timbre.llaman': [
    'Llaman a la puerta',
    'Someone is at the door',
    'هناك من يطرق الباب'
  ],
  'timbre.toca': [
    'Abre Auré para ver quién es.',
    'Open Auré to see who it is.',
    'افتح أوري لترى من هو.'
  ],
  'timbre.sinCamara': [
    'No hay ninguna cámara para ver la entrada.',
    'There is no camera covering the entrance.',
    'لا توجد كاميرا تغطي المدخل.'
  ],

  // Historial
  'historial.titulo': ['Historial', 'History', 'السجل'],
  'historial.sub': [
    'Lo que ha pasado en casa en los dos últimos días',
    'What happened at home over the last two days',
    'ما حدث في المنزل خلال اليومين الماضيين'
  ],
  'hist.hoy': ['Hoy', 'Today', 'اليوم'],
  'hist.ayer': ['Ayer', 'Yesterday', 'أمس'],
  'hist.vacio': [
    'Todo tranquilo: no ha pasado nada importante.',
    'All quiet: nothing important has happened.',
    'كل شيء هادئ: لم يحدث شيء مهم.'
  ],
  'hist.llega': [
    '{n} ha llegado a casa',
    '{n} arrived home',
    'وصل {n} إلى المنزل'
  ],
  'hist.sale': ['{n} se ha ido', '{n} left', 'غادر {n}'],
  'hist.abre': ['Se ha abierto: {n}', 'Opened: {n}', 'فُتح: {n}'],
  'hist.cierra': ['Se ha cerrado: {n}', 'Closed: {n}', 'أُغلق: {n}'],
  'hist.abreCerradura': [
    'Cerradura abierta: {n}',
    'Lock opened: {n}',
    'فُتح القفل: {n}'
  ],
  'hist.cierraCerradura': [
    'Cerradura cerrada: {n}',
    'Lock closed: {n}',
    'أُغلق القفل: {n}'
  ],
  'hist.alarmaOn': ['Alarma conectada', 'Alarm armed', 'تم تفعيل الإنذار'],
  'hist.alarmaOff': [
    'Alarma desconectada',
    'Alarm disarmed',
    'تم إلغاء الإنذار'
  ],
  'hist.alarmaSalta': [
    '¡Ha saltado la alarma!',
    'The alarm went off!',
    'انطلق الإنذار!'
  ],
  'hist.escena': ['Escena: {n}', 'Scene: {n}', 'مشهد: {n}'],
  'hist.subePersiana': [
    'Persiana subida: {n}',
    'Blind raised: {n}',
    'رُفعت الستارة: {n}'
  ],
  'hist.bajaPersiana': [
    'Persiana bajada: {n}',
    'Blind lowered: {n}',
    'أُنزلت الستارة: {n}'
  ],

  // Resumen de la mañana
  'manana.hoy': ['HOY', 'TODAY', 'اليوم'],
  'manana.casa': ['LA CASA', 'YOUR HOME', 'المنزل'],
  'manana.alarmaOn': [
    'La alarma está conectada',
    'The alarm is armed',
    'الإنذار مفعّل'
  ],
  'manana.alarmaOff': [
    'La alarma está desconectada',
    'The alarm is disarmed',
    'الإنذار غير مفعّل'
  ],
  'manana.todoCerrado': [
    'Puertas y ventanas cerradas',
    'Doors and windows closed',
    'الأبواب والنوافذ مغلقة'
  ],
  'manana.abiertas': ['Abierto: {lista}', 'Open: {lista}', 'مفتوح: {lista}'],
  'manana.empezar': ['Empezar el día', 'Start the day', 'ابدأ اليوم'],

  // Pilas
  'pilas.titulo': ['Pila baja', 'Low battery', 'بطارية منخفضة'],
  'pilas.baja': [
    '{n} está al {p} %. Cámbiale la pila pronto.',
    '{n} is at {p}%. Replace the battery soon.',
    '{n} عند {p}٪. استبدل البطارية قريبًا.'
  ],

  // PIN de la pantalla de pared
  'pin.titulo': ['PIN de esta pantalla', 'Screen PIN', 'رمز هذه الشاشة'],
  'pin.activado': [
    'Activado: los ajustes piden PIN',
    'On: settings ask for a PIN',
    'مفعّل: الإعدادات تطلب الرمز'
  ],
  'pin.sinPoner': [
    'Sin PIN: cualquiera puede abrir los ajustes',
    'No PIN: anyone can open settings',
    'بلا رمز: يمكن لأي شخص فتح الإعدادات'
  ],
  'pin.pide': ['Escribe el PIN', 'Enter the PIN', 'أدخل الرمز'],
  'pin.actual': ['PIN actual', 'Current PIN', 'الرمز الحالي'],
  'pin.nuevo': [
    'Nuevo PIN de 4 cifras',
    'New 4-digit PIN',
    'رمز جديد من 4 أرقام'
  ],
  'pin.repite': ['Repite el PIN', 'Repeat the PIN', 'أعد إدخال الرمز'],
  'pin.mal': ['PIN incorrecto.', 'Wrong PIN.', 'رمز غير صحيح.'],
  'pin.noCoincide': [
    'Los PIN no coinciden.',
    "The PINs don't match.",
    'الرمزان غير متطابقين.'
  ],
  'pin.puesto': ['PIN guardado.', 'PIN saved.', 'تم حفظ الرمز.'],
  'pin.quitado': ['PIN quitado.', 'PIN removed.', 'تمت إزالة الرمز.'],
  'pin.sinPin': ['Quitar PIN', 'Remove PIN', 'إزالة الرمز'],
  'pin.borrar': ['Borrar', 'Delete', 'حذف'],

  // Rutinas
  'rutina.titulo': ['Rutinas', 'Routines', 'الروتينات'],
  'rutina.pista': [
    'Díselo a Auré: «todos los días a las 7 sube las persianas» o «de lunes a viernes a las 8 enciende la cafetera».',
    'Tell Auré: "every day at 7 open the blinds" or "every weekday at 8 turn on the coffee machine".',
    'قل لأوري: «كل يوم الساعة 7 ارفع الستائر».'
  ],
  'rutina.borrar': ['Borrar rutina', 'Delete routine', 'حذف الروتين'],
  'rutina.diario': ['Todos los días', 'Every day', 'كل يوم'],
  'rutina.laborables': ['De lunes a viernes', 'Weekdays', 'أيام العمل'],
  'rutina.finde': ['Los fines de semana', 'Weekends', 'عطلة نهاية الأسبوع'],
  'rutina.hecha': [
    'Hecho. {cuando} a las {h}: «{o}». La verás en Mis preferencias, en Rutinas.',
    'Done. {cuando} at {h}: "{o}". You will find it in My preferences, under Routines.',
    'تم. {cuando} الساعة {h}: «{o}».'
  ],
  'rutina.soloPropietario': [
    'Solo el propietario de la casa puede crear rutinas.',
    'Only the home owner can create routines.',
    'يمكن لمالك المنزل فقط إنشاء الروتينات.'
  ],

  // Invitados
  'inv.titulo': ['Invitados', 'Guests', 'الضيوف'],
  'inv.sub': [
    'Acceso temporal con QR que caduca solo',
    'Temporary QR access that expires by itself',
    'وصول مؤقت برمز QR ينتهي تلقائيًا'
  ],
  'inv.explica': [
    'Para el servicio, una niñera o un huésped. Ven solo las estancias que elijas y el acceso se borra solo al caducar.',
    'For staff, a nanny or a guest. They only see the rooms you choose, and access is deleted when it expires.',
    'للعاملين أو المربية أو الضيف. يرون الغرف التي تختارها فقط، ويُحذف الوصول عند انتهائه.'
  ],
  'inv.ninguno': [
    'No hay invitados ahora mismo.',
    'No guests right now.',
    'لا يوجد ضيوف حاليًا.'
  ],
  'inv.nuevo': ['Nuevo invitado', 'New guest', 'ضيف جديد'],
  'inv.nombre': ['Nombre', 'Name', 'الاسم'],
  'inv.sinNombre': ['Invitado', 'Guest', 'ضيف'],
  'inv.cuanto': ['¿Cuánto tiempo?', 'For how long?', 'لأي مدة؟'],
  'inv.1dia': ['1 día', '1 day', 'يوم'],
  'inv.3dias': ['3 días', '3 days', '3 أيام'],
  'inv.semana': ['1 semana', '1 week', 'أسبوع'],
  'inv.mes': ['1 mes', '1 month', 'شهر'],
  'inv.estancias': [
    '¿Qué estancias puede usar?',
    'Which rooms can they use?',
    'ما الغرف التي يمكنه استخدامها؟'
  ],
  'inv.soloCasa': ['Solo dentro de casa', 'Only at home', 'داخل المنزل فقط'],
  'inv.soloCasaSub': [
    'No podrá entrar desde fuera',
    "They can't connect from outside",
    'لن يتمكن من الدخول من الخارج'
  ],
  'inv.crear': ['Crear', 'Create', 'إنشاء'],
  'inv.error': [
    'No he podido crear el invitado. Hace falta entrar como propietario.',
    "I couldn't create the guest. You need to be signed in as the owner.",
    'تعذّر إنشاء الضيف. يجب الدخول كمالك.'
  ],
  'inv.listo': ['Acceso listo', 'Access ready', 'الوصول جاهز'],
  'inv.hasta': ['Hasta el {f}', 'Until {f}', 'حتى {f}'],
  'inv.caducado': ['Caducado', 'Expired', 'منتهٍ'],
  'inv.permisos': [
    '¿Qué puede controlar?',
    'What can they control?',
    'ما الذي يمكنه التحكم به؟'
  ],
  'inv.scope.luces': ['Luces', 'Lights', 'الأضواء'],
  'inv.scope.clima': ['Clima', 'Climate', 'المناخ'],
  'inv.scope.persianas': ['Persianas', 'Blinds', 'الستائر'],
  'inv.scope.musica': ['Música', 'Music', 'الموسيقى'],
  'inv.scope.tele': ['Tele', 'TV', 'التلفاز'],
  'inv.seleccionObligatoria': [
    'Elige al menos una estancia y un permiso.',
    'Choose at least one room and one permission.',
    'اختر غرفة وصلاحية واحدة على الأقل.'
  ],
  'inv.estado.active': ['Activa', 'Active', 'نشطة'],
  'inv.estado.redeemed': ['Canjeada', 'Redeemed', 'مستخدمة'],
  'inv.estado.expired': ['Caducada', 'Expired', 'منتهية'],
  'inv.estado.revoked': ['Revocada', 'Revoked', 'ملغاة'],
  'inv.codigoInvalido': [
    'La invitación no es válida o ya se ha usado.',
    'The invitation is invalid or has already been used.',
    'الدعوة غير صالحة أو استُخدمت بالفعل.'
  ],
  'inv.redireccion': [
    'El servidor intentó redirigir el canje. Por seguridad, se ha cancelado.',
    'The server tried to redirect redemption. It was cancelled for security.',
    'حاول الخادم إعادة توجيه الاستبدال، فأُلغي لأسباب أمنية.'
  ],
  'inv.caducadoTuyo': [
    'Tu acceso de invitado ha caducado.',
    'Your guest access has expired.',
    'انتهى وصولك كضيف.'
  ],
  'inv.legacyDesactivado': [
    'Por seguridad, el acceso de invitado antiguo se ha cerrado. El propietario deberá darte acceso con el nuevo sistema cuando esté disponible.',
    'For security, legacy guest access has been closed. The owner will need to grant access through the new system when available.',
    'لأسباب أمنية، تم إغلاق وصول الضيف القديم. سيحتاج المالك إلى منحك الوصول عبر النظام الجديد عند توفره.'
  ],
  'inv.quitar': ['Quitar acceso', 'Remove access', 'إزالة الوصول'],
  'inv.qrExplica': [
    'Que lo escanee con la app de Auré, en «Escanear código QR». Entra solo, sin contraseña.',
    'Have them scan it with the Auré app, under "Scan QR code". It signs in by itself.',
    'اطلب منه مسحه من تطبيق أوري عبر «امسح رمز QR». يدخل تلقائيًا.'
  ],

  // Modo instalador
  'inst.titulo': ['Modo instalador', 'Installer mode', 'وضع المُركِّب'],
  'inst.sub': [
    'Comprobar que toda la casa responde',
    'Check that the whole home responds',
    'التحقق من استجابة المنزل بالكامل'
  ],
  'inst.conectada': ['Casa conectada', 'Home connected', 'المنزل متصل'],
  'inst.sinConexion': [
    'Sin conexión con la casa',
    'No connection to the home',
    'لا اتصال بالمنزل'
  ],
  'inst.estancias': ['estancias', 'rooms', 'غرف'],
  'inst.aparatos': ['aparatos', 'devices', 'أجهزة'],
  'inst.micros': ['micrófonos', 'microphones', 'ميكروفونات'],
  'inst.camaras': ['cámaras', 'cameras', 'كاميرات'],
  'inst.fallan': ['no responden', 'not responding', 'لا تستجيب'],
  'inst.todoResponde': [
    'Todo responde',
    'Everything responds',
    'كل شيء يستجيب'
  ],
  'inst.noResponden': ['No responden', 'Not responding', 'لا تستجيب'],
  'inst.sinEstancia': ['sin estancia', 'no room', 'بلا غرفة'],
  'inst.microsSinEstancia': [
    'Micrófonos sin estancia',
    'Microphones without a room',
    'ميكروفونات بلا غرفة'
  ],
  'inst.asignaEstancia': [
    'asígnale una estancia',
    'assign it a room',
    'خصّص له غرفة'
  ],
  'inst.porEstancia': ['Estancia por estancia', 'Room by room', 'غرفة غرفة'],
  'inst.resumenEstancia': [
    '{a} aparatos · {l} luces · {m} micrófonos',
    '{a} devices · {l} lights · {m} microphones',
    '{a} أجهزة · {l} أضواء · {m} ميكروفونات'
  ],
  'inst.microListo': ['micrófono listo', 'microphone ready', 'الميكروفون جاهز'],
  'inst.microNoResponde': [
    'micrófono sin respuesta',
    'microphone not responding',
    'الميكروفون لا يستجيب'
  ],
  'inst.parpadear': ['Parpadear luces', 'Flash lights', 'وميض الأضواء'],
  'inst.probarVoz': ['Probar voz', 'Test voice', 'اختبار الصوت'],
  'inst.mensajePrueba': [
    'Prueba de sonido en {a}. Si me oyes bien, todo está listo.',
    'Sound check in {a}. If you can hear me, everything is ready.',
    'اختبار الصوت في {a}. إن كنت تسمعني فكل شيء جاهز.'
  ],
  'inst.aparatosFisicos': [
    'aparatos físicos',
    'physical devices',
    'أجهزة فعلية'
  ],
  'inst.copiarDiagnostico': [
    'Copiar diagnóstico seguro',
    'Copy safe diagnostic',
    'نسخ تشخيص آمن'
  ],
  'inst.preparandoInventario': [
    'Preparando inventario…',
    'Preparing inventory…',
    'جارٍ إعداد قائمة الأجهزة…'
  ],
  'inst.diagnosticoCopiado': [
    'Diagnóstico copiado. No incluye nombres, direcciones ni identificadores reales.',
    'Diagnostic copied. It contains no names, addresses or real identifiers.',
    'تم نسخ التشخيص. لا يتضمن أسماء أو عناوين أو معرّفات حقيقية.'
  ],
  'inst.diagnosticoPrivado': [
    'Solo incluye capacidades, disponibilidad y referencias anónimas para soporte.',
    'Only capabilities, availability and anonymous support references are included.',
    'يتضمن فقط الإمكانات والتوفر ومراجع دعم مجهولة.'
  ],
  'inst.escucha': [
    'Escucha el altavoz de esa estancia.',
    'Listen to the speaker in that room.',
    'استمع إلى مكبر الصوت في تلك الغرفة.'
  ],
  'inst.pilas': ['Pilas', 'Batteries', 'البطاريات'],
  'inst.pilaBien': ['bien', 'ok', 'جيدة'],

  // Varias casas
  'casas.titulo': ['Mis casas', 'My homes', 'منازلي'],
  'casas.sub': [
    '{n} casas · ahora en {c}',
    '{n} homes · now at {c}',
    '{n} منازل · الآن في {c}'
  ],
  'casas.una': [
    'Añade la casa de la playa, la villa o la oficina y cambia con un toque.',
    'Add the beach house, the villa or the office and switch with one tap.',
    'أضف منزل الشاطئ أو الفيلا أو المكتب وانتقل بلمسة.'
  ],
  'casas.anadir': [
    '+ Añadir otra casa',
    '+ Add another home',
    '+ أضف منزلًا آخر'
  ],
  'casas.volver': ['Volver a {c}', 'Back to {c}', 'العودة إلى {c}'],
  'casas.activa': ['Abierta ahora', 'Open now', 'مفتوح الآن'],
  'casas.renombrar': ['Cambiar nombre', 'Rename', 'إعادة التسمية'],
  'casas.nombre': ['Nombre de la casa', 'Home name', 'اسم المنزل'],
  'casas.nombreAyuda': [
    'Por ejemplo: Chalet, Playa, Villa Dubái.',
    'For example: Chalet, Beach, Dubai Villa.',
    'مثلًا: الشاليه، الشاطئ، فيلا دبي.'
  ],
  'casas.quitar': [
    'Quitar de este móvil',
    'Remove from this phone',
    'إزالة من هذا الهاتف'
  ],
  'casas.quitarPregunta': [
    '¿Quitar «{c}» de este móvil? La casa no cambia: solo deja de aparecer aquí.',
    'Remove "{c}" from this phone? The home itself is not changed: it just stops showing here.',
    'إزالة «{c}» من هذا الهاتف؟ لن يتغير المنزل، فقط لن يظهر هنا.'
  ],

  // Color de las luces
  'luz.colorBoton': ['Color de la luz', 'Light colour', 'لون الضوء'],
  'luz.brillo': ['BRILLO', 'BRIGHTNESS', 'السطوع'],
  'luz.blanco': ['BLANCO', 'WHITE', 'الأبيض'],
  'luz.calida': ['Cálida', 'Warm', 'دافئ'],
  'luz.neutra': ['Neutra', 'Neutral', 'محايد'],
  'luz.fria': ['Fría', 'Cool', 'بارد'],
  'luz.colores': ['COLORES', 'COLOURS', 'الألوان'],
  'luz.tono': ['TONO', 'HUE', 'الدرجة'],
  'luz.intensidad': ['INTENSIDAD DEL COLOR', 'COLOUR INTENSITY', 'شدة اللون'],
  'luz.soloBrillo': [
    'Esta luz solo permite cambiar el brillo.',
    'This light only allows changing the brightness.',
    'هذا الضوء يسمح بتغيير السطوع فقط.'
  ],
  'luz.ambar': ['Ámbar', 'Amber', 'كهرماني'],
  'luz.coral': ['Coral', 'Coral', 'مرجاني'],
  'luz.rojo': ['Rojo', 'Red', 'أحمر'],
  'luz.rosa': ['Rosa', 'Pink', 'وردي'],
  'luz.lavanda': ['Lavanda', 'Lavender', 'لافندر'],
  'luz.azul': ['Azul', 'Blue', 'أزرق'],
  'luz.turquesa': ['Turquesa', 'Turquoise', 'فيروزي'],
  'luz.verde': ['Verde', 'Green', 'أخضر'],

  // Auré Conecta
  'conecta.titulo': ['Auré Conecta', 'Auré Connect', 'أوري كونكت'],
  'conecta.tituloCorto': ['Conecta', 'Connect', 'اتصل'],
  'conecta.sub': [
    'Dispositivos, cuentas y servicios en un solo lugar',
    'Devices, accounts and services in one place',
    'الأجهزة والحسابات والخدمات في مكان واحد'
  ],
  'conecta.actividad': [
    'Actividad y permisos',
    'Activity and permissions',
    'النشاط والأذونات'
  ],
  'conecta.hero': [
    'Todo lo que usas, en buenas manos.',
    'Everything you use, in good hands.',
    'كل ما تستخدمه في أيدٍ أمينة.'
  ],
  'conecta.heroSub': [
    'Busca una marca, un dispositivo o una app. Auré te dirá con claridad qué puede conectar hoy y qué podemos preparar para ti.',
    'Search for a brand, device or app. Auré will clearly tell you what can connect today and what can be prepared for you.',
    'ابحث عن علامة أو جهاز أو تطبيق. ستوضح أوري ما يمكن توصيله اليوم وما يمكن إعداده لك.'
  ],
  'conecta.buscar': [
    '¿Qué quieres conectar?',
    'What would you like to connect?',
    'ماذا تريد أن توصل؟'
  ],
  'conecta.limpiar': ['Limpiar búsqueda', 'Clear search', 'مسح البحث'],
  'conecta.todos': ['Todo', 'All', 'الكل'],
  'conecta.cat.hogar': ['Casa', 'Home', 'المنزل'],
  'conecta.cat.musica': ['Música', 'Music', 'الموسيقى'],
  'conecta.cat.entretenimiento': [
    'Entretenimiento',
    'Entertainment',
    'الترفيه'
  ],
  'conecta.cat.movilidad': ['Movilidad', 'Mobility', 'التنقل'],
  'conecta.cat.compras': ['Compras', 'Shopping', 'التسوق'],
  'conecta.cat.bienestar': ['Bienestar', 'Wellbeing', 'العافية'],
  'conecta.cat.productividad': ['Productividad', 'Productivity', 'الإنتاجية'],
  'conecta.cat.otros': ['Otros', 'Other', 'أخرى'],
  'conecta.casaLista': [
    'Tu casa está lista',
    'Your home is ready',
    'منزلك جاهز'
  ],
  'conecta.casaSinConexion': [
    'Tu casa está sin conexión',
    'Your home is offline',
    'منزلك غير متصل'
  ],
  'conecta.casaResumen': [
    '{h} estancias · {d} controles disponibles',
    '{h} rooms · {d} controls available',
    '{h} غرف · {d} عناصر تحكم متاحة'
  ],
  'conecta.casaResumenUno': [
    '{h} estancias · 1 control disponible',
    '{h} rooms · 1 control available',
    '{h} غرف · عنصر تحكم واحد متاح'
  ],
  'conecta.casaResumenVarios': [
    '{h} estancias · {d} controles disponibles',
    '{h} rooms · {d} controls available',
    '{h} غرف · {d} عناصر تحكم متاحة'
  ],
  'conecta.casaResumen11': [
    '1 estancia · 1 control disponible',
    '1 room · 1 control available',
    'غرفة واحدة · عنصر تحكم واحد متاح'
  ],
  'conecta.casaResumen1N': [
    '1 estancia · {d} controles disponibles',
    '1 room · {d} controls available',
    'غرفة واحدة · {d} عناصر تحكم متاحة'
  ],
  'conecta.casaResumenN1': [
    '{h} estancias · 1 control disponible',
    '{h} rooms · 1 control available',
    '{h} غرف · عنصر تحكم واحد متاح'
  ],
  'conecta.casaResumenNN': [
    '{h} estancias · {d} controles disponibles',
    '{h} rooms · {d} controls available',
    '{h} غرف · {d} عناصر تحكم متاحة'
  ],
  'conecta.explorar': [
    'Explorar conexiones',
    'Explore connections',
    'استكشف الاتصالات'
  ],
  'conecta.resultados': [
    'Resultados para «{q}»',
    'Results for “{q}”',
    'نتائج «{q}»'
  ],
  'conecta.estado.conectado': ['Conectado', 'Connected', 'متصل'],
  'conecta.estado.noConectado': [
    'No conectado',
    'Not connected',
    'غير متصل بالحساب'
  ],
  'conecta.estado.comprobando': [
    'Comprobando conexión…',
    'Checking connection…',
    'جارٍ التحقق من الاتصال…'
  ],
  'conecta.estado.sinConexion': ['Sin conexión', 'Offline', 'غير متصل'],
  'conecta.estado.disponible': [
    'Disponible en tu casa',
    'Available in your home',
    'متاح في منزلك'
  ],
  'conecta.estado.beta': ['Acceso anticipado', 'Early access', 'وصول مبكر'],
  'conecta.estado.proximamente': [
    'Compatibilidad por preparar',
    'Compatibility to be prepared',
    'التوافق قيد الإعداد'
  ],
  'conecta.item.ha': [
    'La conexión privada entre Auré y los dispositivos de tu casa.',
    'The private connection between Auré and your home devices.',
    'الاتصال الخاص بين أوري وأجهزة منزلك.'
  ],
  'conecta.item.matter': [
    'Añade dispositivos compatibles mediante su código de configuración.',
    'Add compatible devices using their setup code.',
    'أضف الأجهزة المتوافقة باستخدام رمز الإعداد.'
  ],
  'conecta.item.spotify': [
    'Pide música y controla la reproducción con naturalidad.',
    'Ask for music and control playback naturally.',
    'اطلب الموسيقى وتحكم في التشغيل بسهولة.'
  ],
  'conecta.item.luces': [
    'Controla luces, ambientes y automatizaciones.',
    'Control lights, moods and automations.',
    'تحكم في الأضواء والأجواء والأتمتة.'
  ],
  'conecta.item.sensores': [
    'Sensores y accesorios para que la casa entienda lo que ocurre.',
    'Sensors and accessories that help your home understand what is happening.',
    'حساسات وملحقات تساعد منزلك على فهم ما يحدث.'
  ],
  'conecta.item.altavoces': [
    'Música y sonido sincronizados en tus estancias.',
    'Music and sound synced across your rooms.',
    'موسيقى وصوت متزامنان في غرفك.'
  ],
  'conecta.item.musica': [
    'Tu biblioteca y tus recomendaciones desde Auré.',
    'Your library and recommendations through Auré.',
    'مكتبتك وتوصياتك عبر أوري.'
  ],
  'conecta.item.streaming': [
    'Abre tus contenidos y controla la televisión por voz.',
    'Open your content and control the TV by voice.',
    'افتح محتواك وتحكم في التلفاز بالصوت.'
  ],
  'conecta.item.aspirador': [
    'Limpieza por estancias, horarios y rutinas.',
    'Cleaning by room, schedule and routine.',
    'تنظيف حسب الغرفة والجدول والروتين.'
  ],
  'conecta.item.transporte': [
    'Pide un trayecto y consulta su llegada.',
    'Request a ride and check its arrival.',
    'اطلب رحلة وتحقق من وصولها.'
  ],
  'conecta.item.comida': [
    'Pide comida con confirmación antes de pagar.',
    'Order food with confirmation before payment.',
    'اطلب الطعام مع التأكيد قبل الدفع.'
  ],
  'conecta.item.calendario': [
    'Consulta tu agenda y prepara tus días.',
    'Check your calendar and prepare your days.',
    'راجع جدولك واستعد لأيامك.'
  ],
  'conecta.item.coche': [
    'Consulta y controla funciones compatibles de tu vehículo.',
    'Check and control compatible vehicle features.',
    'تحقق من وظائف سيارتك المتوافقة وتحكم بها.'
  ],
  'conecta.item.servicio': [
    'Un servicio disponible para tu casa, anunciado de forma segura por tu Auré Hub.',
    'A service available to your home, securely announced by your Auré Hub.',
    'خدمة متاحة لمنزلك ويعلن عنها مركز أوري بأمان.'
  ],
  'conecta.cap.dispositivos': [
    'Ver y controlar dispositivos compatibles',
    'View and control compatible devices',
    'عرض الأجهزة المتوافقة والتحكم بها'
  ],
  'conecta.cap.local': [
    'Seguir funcionando dentro de casa con privacidad',
    'Keep working privately within your home',
    'الاستمرار في العمل بخصوصية داخل منزلك'
  ],
  'conecta.cap.musica': [
    'Reproducir, pausar y elegir música',
    'Play, pause and choose music',
    'تشغيل الموسيقى وإيقافها واختيارها'
  ],
  'conecta.cap.cuenta': [
    'Usar solo los permisos que autorices',
    'Use only the permissions you approve',
    'استخدام الأذونات التي توافق عليها فقط'
  ],
  'conecta.cap.luces': [
    'Controlar luces y ambientes',
    'Control lights and moods',
    'التحكم في الأضواء والأجواء'
  ],
  'conecta.cap.tele': [
    'Abrir contenidos y controlar la reproducción',
    'Open content and control playback',
    'فتح المحتوى والتحكم في التشغيل'
  ],
  'conecta.cap.limpieza': [
    'Iniciar y organizar la limpieza',
    'Start and organise cleaning',
    'بدء التنظيف وتنظيمه'
  ],
  'conecta.cap.movilidad': [
    'Preparar trayectos con confirmación',
    'Prepare rides with confirmation',
    'إعداد الرحلات مع التأكيد'
  ],
  'conecta.cap.pedidos': [
    'Preparar pedidos sin pagar sin tu permiso',
    'Prepare orders without paying without your permission',
    'إعداد الطلبات دون دفع من غير إذنك'
  ],
  'conecta.cap.agenda': [
    'Consultar y organizar tu agenda',
    'Check and organise your calendar',
    'مراجعة جدولك وتنظيمه'
  ],
  'conecta.cap.coche': [
    'Consultar funciones compatibles del vehículo',
    'Check compatible vehicle features',
    'التحقق من وظائف السيارة المتوافقة'
  ],
  'conecta.noEncontrado': [
    'Aún no encuentro «{q}» entre las conexiones de Auré.',
    'I cannot find “{q}” among Auré connections yet.',
    'لا أجد «{q}» ضمن اتصالات أوري بعد.'
  ],
  'conecta.noEncontradoSub': [
    'Guarda la petición y podremos estudiar la vía más segura para conectarlo.',
    'Save the request so we can study the safest way to connect it.',
    'احفظ الطلب لنتمكن من دراسة أكثر الطرق أمانًا لتوصيله.'
  ],
  'conecta.solicitar': [
    'Solicitar esta integración',
    'Request this integration',
    'اطلب هذا التكامل'
  ],
  'conecta.falta': [
    '¿No encuentras lo que buscas?',
    'Cannot find what you need?',
    'ألا تجد ما تحتاجه؟'
  ],
  'conecta.faltaSub': [
    'Díselo a Auré con tus propias palabras.',
    'Tell Auré in your own words.',
    'أخبر أوري بكلماتك.'
  ],
  'conecta.pedir': ['Pedir', 'Request', 'اطلب'],
  'conecta.podra': [
    'Qué podrá hacer Auré',
    'What Auré will be able to do',
    'ما ستتمكن أوري من فعله'
  ],
  'conecta.privacidad': [
    'Las cuentas se autorizan siempre en la página oficial del proveedor. Auré nunca necesita ver tu contraseña y podrás desconectar el servicio cuando quieras.',
    'Accounts are always authorised on the provider’s official page. Auré never needs to see your password, and you can disconnect the service whenever you like.',
    'تتم الموافقة على الحسابات دائمًا في الصفحة الرسمية للمزود. لا تحتاج أوري لرؤية كلمة مرورك ويمكنك فصل الخدمة متى شئت.'
  ],
  'conecta.listado': ['Listo', 'Done', 'تم'],
  'conecta.conectar': ['Conectar {s}', 'Connect {s}', 'توصيل {s}'],
  'conecta.preparando': [
    'Abriendo la conexión segura con {s}…',
    'Opening the secure connection to {s}…',
    'جارٍ فتح الاتصال الآمن مع {s}…'
  ],
  'conecta.errorTiempo': [
    '{s} no ha respondido a tiempo. No se ha abierto ninguna página.',
    '{s} did not respond in time. No page was opened.',
    'لم تستجب {s} في الوقت المحدد. لم تُفتح أي صفحة.'
  ],
  'conecta.errorUrl': [
    'La dirección de conexión de {s} no es válida o segura. No se ha abierto.',
    'The {s} connection address is invalid or unsafe. It was not opened.',
    'عنوان اتصال {s} غير صالح أو غير آمن. لم يتم فتحه.'
  ],
  'conecta.errorNoDisponible': [
    'La casa no está disponible para pedir esta conexión.',
    'Your home is not available to request this connection.',
    'المنزل غير متاح لطلب هذا الاتصال.'
  ],
  'conecta.errorAbrir': [
    'No he podido abrir la página oficial de {s}. Inténtalo otra vez.',
    'I could not open the official {s} page. Please try again.',
    'تعذر فتح صفحة {s} الرسمية. حاول مرة أخرى.'
  ],
  'conecta.desconectar': ['Desconectar {s}', 'Disconnect {s}', 'فصل {s}'],
  'conecta.desconectarPregunta': [
    '¿Desconectar {s}?',
    'Disconnect {s}?',
    'فصل {s}؟'
  ],
  'conecta.desconectarSub': [
    'Auré dejará de usar esta cuenta hasta que vuelvas a conectarla.',
    'Auré will stop using this account until you connect it again.',
    'ستتوقف أوري عن استخدام هذا الحساب حتى تعيد توصيله.'
  ],
  'conecta.desconectarAccion': ['Desconectar', 'Disconnect', 'فصل'],
  'conecta.desconexionPedida': [
    'He solicitado desconectar {s}.',
    'I have requested that {s} be disconnected.',
    'طلبت فصل {s}.'
  ],
  'conecta.solicitudTitulo': [
    'Pide una nueva conexión',
    'Request a new connection',
    'اطلب اتصالًا جديدًا'
  ],
  'conecta.solicitudSub': [
    'Dime qué quieres conectar y para qué. No incluyas contraseñas ni datos bancarios.',
    'Tell me what you want to connect and why. Do not include passwords or banking details.',
    'أخبرني بما تريد توصيله ولماذا. لا تضع كلمات مرور أو بيانات مصرفية.'
  ],
  'conecta.nombreServicio': [
    'Dispositivo, marca o aplicación',
    'Device, brand or app',
    'الجهاز أو العلامة أو التطبيق'
  ],
  'conecta.uso': [
    '¿Qué te gustaría pedirle a Auré?',
    'What would you like to ask Auré?',
    'ماذا تريد أن تطلب من أوري؟'
  ],
  'conecta.usoEjemplo': [
    'Por ejemplo: que limpie el salón al salir',
    'For example: clean the living room when I leave',
    'مثال: تنظيف غرفة المعيشة عند خروجي'
  ],
  'conecta.datos': [
    'La solicitud se guarda de forma privada durante un máximo de 30 días. Si tu casa está sin conexión, Auré volverá a intentarlo después.',
    'The request is stored privately for up to 30 days. If your home is offline, Auré will try again later.',
    'يُحفظ الطلب بشكل خاص لمدة تصل إلى 30 يومًا. إذا كان منزلك غير متصل فستحاول أوري لاحقًا.'
  ],
  'conecta.guardarSolicitud': [
    'Guardar solicitud',
    'Save request',
    'حفظ الطلب'
  ],
  'conecta.guardando': ['Guardando…', 'Saving…', 'جارٍ الحفظ…'],
  'conecta.faltaNombre': [
    'Escribe qué quieres conectar.',
    'Enter what you want to connect.',
    'اكتب ما تريد توصيله.'
  ],
  'conecta.solicitudEnviada': [
    'Solicitud enviada para revisión. Aún no está conectado.',
    'Request sent for review. It is not connected yet.',
    'أُرسل الطلب للمراجعة. لم يتم الاتصال بعد.'
  ],
  'conecta.solicitudPendiente': [
    'Solicitud guardada en este dispositivo y pendiente de envío para revisión. Aún no está conectado.',
    'Request saved on this device and pending delivery for review. It is not connected yet.',
    'حُفظ الطلب على هذا الجهاز وينتظر الإرسال للمراجعة. لم يتم الاتصال بعد.'
  ],
  'conecta.errorGuardar': [
    'No he podido guardar la solicitud. Inténtalo otra vez.',
    'I could not save the request. Please try again.',
    'تعذر حفظ الطلب. حاول مرة أخرى.'
  ],
  // Asistente de instalación · Fase 1
  'install.welcome': ['Instalar una casa', 'Install a home', 'تثبيت منزل'],
  'install.welcomeSub': ['Configura, comprueba y entrega sin salir de Auré.', 'Configure, verify and hand over without leaving Auré.', 'قم بالإعداد والتحقق والتسليم دون مغادرة أوري.'],
  'install.new': ['Nueva instalación', 'New installation', 'تثبيت جديد'],
  'install.newSub': ['Empieza con el QR de la caja', 'Start with the box QR', 'ابدأ برمز QR الخاص بالصندوق'],
  'install.continue': ['Continuar instalación', 'Continue installation', 'متابعة التثبيت'],
  'install.continueSub': ['Retoma el último paso guardado', 'Resume the last saved step', 'استئناف آخر خطوة محفوظة'],
  'install.checkHome': ['Comprobar casa', 'Check home', 'فحص المنزل'],
  'install.checkHomeSub': ['Diagnóstico actual de aparatos y estancias', 'Current device and room diagnostics', 'تشخيص الأجهزة والغرف الحالي'],
  'install.step': ['Paso {n} de {total}', 'Step {n} of {total}', 'الخطوة {n} من {total}'],
  'install.back': ['Atrás', 'Back', 'رجوع'], 'install.skip': ['Saltar', 'Skip', 'تخطي'], 'install.next': ['Siguiente', 'Next', 'التالي'],
  'install.p1': ['Conectar con la caja', 'Connect to the box', 'الاتصال بالصندوق'],
  'install.p1Help': ['Escanea la pegatina. Solo se aceptan códigos de caja Auré válidos.', 'Scan the sticker. Only valid Auré box codes are accepted.', 'امسح الملصق. تُقبل رموز صندوق أوري الصالحة فقط.'],
  'install.scanBox': ['Escanear QR de la caja', 'Scan box QR', 'مسح QR للصندوق'],
  'install.p1Checks': ['Comprobaremos plantilla, internet, hora y zona horaria.', 'We will check template, internet, time and time zone.', 'سنتحقق من القالب والإنترنت والوقت والمنطقة الزمنية.'],
  'install.p2': ['Datos de la casa', 'Home details', 'بيانات المنزل'], 'install.homeName': ['Nombre de la casa', 'Home name', 'اسم المنزل'],
  'install.country': ['País', 'Country', 'البلد'], 'install.location': ['Ubicación aproximada', 'Approximate location', 'الموقع التقريبي'], 'install.language': ['Idioma principal', 'Primary language', 'اللغة الرئيسية'], 'install.homeKind': ['Tipo de casa', 'Home type', 'نوع المنزل'],
  'install.kind.apartment': ['Piso', 'Apartment', 'شقة'], 'install.kind.house': ['Chalet', 'House', 'منزل'], 'install.kind.villa': ['Villa', 'Villa', 'فيلا'],
  'install.p3': ['Estancias', 'Rooms', 'الغرف'], 'install.addRoom': ['Añadir estancia', 'Add room', 'إضافة غرفة'], 'install.confirmChange': ['Confirma el cambio', 'Confirm the change', 'تأكيد التغيير'], 'install.confirm': ['Confirmar', 'Confirm', 'تأكيد'],
  'install.p4': ['Aparatos', 'Devices', 'الأجهزة'], 'install.search': ['Buscar', 'Search', 'بحث'], 'install.noNewDevices': ['Aún no hay aparatos nuevos.', 'No new devices yet.', 'لا توجد أجهزة جديدة بعد.'], 'install.heaterSafety': ['Los calefactores tendrán apagado de seguridad de 2 h y no se encenderán con «todo».', 'Heaters get a 2-hour safety shutoff and are excluded from “all on”.', 'ستتوقف المدافئ تلقائيًا بعد ساعتين ولن تعمل مع «تشغيل الكل».'],
  'install.deviceName': ['Nombre del aparato', 'Device name', 'اسم الجهاز'], 'install.room': ['Estancia', 'Room', 'الغرفة'], 'install.aliases': ['Alias, separados por comas', 'Aliases, comma separated', 'الأسماء البديلة مفصولة بفواصل'], 'install.connectedThing': ['Qué hay conectado', 'What is connected', 'ما المتصل'], 'install.device.other': ['Otro', 'Other', 'آخر'], 'install.device.lamp': ['Lámpara', 'Lamp', 'مصباح'], 'install.device.heater': ['Calefactor / radiador', 'Heater / radiator', 'مدفأة'], 'install.device.pool_pump': ['Bomba de piscina', 'Pool pump', 'مضخة مسبح'], 'install.device.charger': ['Cargador', 'Charger', 'شاحن'],
  'install.p10': ['Voz por estancia', 'Voice by room', 'الصوت حسب الغرفة'],
  'install.p12': ['Comprobación final', 'Final check', 'الفحص النهائي'], 'install.runCheck': ['Comprobar ahora', 'Check now', 'تحقق الآن'],
  'install.block.unavailable': ['Aparatos sin respuesta', 'Unresponsive devices', 'أجهزة لا تستجيب'], 'install.block.unassigned': ['Aparatos sin estancia', 'Devices without a room', 'أجهزة بلا غرفة'], 'install.block.microphones': ['Micrófonos sin estancia', 'Microphones without a room', 'ميكروفونات بلا غرفة'], 'install.block.loops': ['Bucles activos', 'Active loops', 'حلقات نشطة'], 'install.block.backup': ['Copia reciente y copias automáticas', 'Fresh and automatic backups', 'نسخة حديثة ونسخ تلقائية'],
  'install.alarmInfo': ['Alarma probada', 'Alarm tested', 'تم اختبار الإنذار'], 'install.informational': ['Informativo', 'Informational', 'للمعلومات'], 'install.backupNow': ['Hacer copia ahora', 'Back up now', 'إنشاء نسخة الآن'], 'install.toHandover': ['Ir a la entrega', 'Go to handover', 'الانتقال للتسليم'],
  'install.p13': ['Entrega al dueño', 'Owner handover', 'التسليم للمالك'], 'install.handoverWarning': ['Al entregar se cerrará la sesión del instalador. El dueño pondrá su contraseña en su propio móvil.', 'Handover closes the installer session. The owner enters their password on their own phone.', 'يؤدي التسليم إلى إغلاق جلسة المثبت. يدخل المالك كلمة مروره على هاتفه.'], 'install.supportAccess': ['Permitir soporte', 'Allow support', 'السماح بالدعم'], 'install.supportSub': ['Solo lectura y diagnóstico; el dueño puede revocarlo.', 'Read-only diagnostics; the owner can revoke it.', 'تشخيص للقراءة فقط ويمكن للمالك إلغاؤه.'], 'install.handover': ['Entregar casa', 'Hand over home', 'تسليم المنزل'], 'install.ownerScan': ['Que el dueño escanee este QR de un solo uso.', 'Have the owner scan this one-time QR.', 'اطلب من المالك مسح رمز QR لمرة واحدة.'], 'install.ownerMemoryOnly': ['Este QR no se guarda en el móvil. Caduca en 24 h.', 'This QR is not stored on the phone. It expires in 24 hours.', 'لا يُحفظ هذا الرمز على الهاتف وتنتهي صلاحيته خلال 24 ساعة.'],
};
