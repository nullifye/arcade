// The game catalogue. Adding a game, wherever it's hosted, is one entry here (see README.md).
//
//   id      lowercase slug; also its arked.game.<id> key and its id in supabase/arked.sql
//   name    shown on the card
//   desc    one short sentence
//   url     the game's https address, on any host listed in AppsWarga's allowed hosts
//   icon    square image in this repo (icons/), shown at 48 px
//   category  one of CATEGORIES: the section it is listed under, and its filter chip
//   tags    2–3 short labels shown on its row, all matched by the search; plus 'Harian' first when
//           it has a Cabaran Harian (not shown, as nearly every game has one; found by a search)
//   status  'live' (playable) or 'soon' (listed under Akan Datang, not playable)
//   added   the date it joined the hub (YYYY-MM-DD): the newest NEW_COUNT live games are tagged
//           Baharu (catalog.js newGames), on a tie the one further down this list first

/** The sections of the list, in order, and the filter chips. */
export const CATEGORIES = [
  { id: 'minda', name: 'Asah Minda' }, // brain training: memory, mental arithmetic
  { id: 'arked', name: 'Arked' }, // quick reflexes, classic arcade
  { id: 'kata', name: 'Kata' }, // word games
  { id: 'tradisional', name: 'Tradisional' }, // Malaysian traditional and school-era games
  { id: 'teka-teki', name: 'Teka-teki' }, // puzzles: numbers, blocks, matching
  { id: 'sukan', name: 'Sukan' }, // sports
  { id: 'simulasi', name: 'Simulasi' }, // life and world sims, played at your own pace
];

export const GAMES = [
  {
    id: 'teka-kata',
    name: 'Teka Kata',
    desc: 'Pecahkan kod nombor dan temui frasa tentang UiTM dan Malaysia.',
    url: 'https://nullifye.github.io/warga-games/teka-kata/',
    icon: 'icons/teka-kata.svg',
    category: 'kata',
    tags: ['Harian', 'Kriptogram', 'Frasa', 'Logik'],
    status: 'live',
    added: '2026-11-17',
  },
  {
    id: 'ular',
    name: 'Ular',
    desc: 'Makan, membesar, dan jangan langgar diri sendiri.',
    url: 'https://nullifye.github.io/warga-games/ular/',
    icon: 'icons/ular.svg',
    category: 'arked',
    tags: ['Klasik', 'Refleks', 'Tanpa Henti'],
    status: 'live',
    added: '2026-11-17',
  },
  {
    id: 'duga-kata',
    name: 'Duga Kata',
    desc: 'Teka perkataan lima huruf dalam enam cubaan.',
    url: 'https://nullifye.github.io/warga-games/duga-kata/',
    icon: 'icons/duga-kata.svg',
    category: 'kata',
    tags: ['Harian', 'Perkataan', '5 Huruf', 'Logik'],
    status: 'live',
    added: '2026-11-17',
  },
  {
    id: 'bina-kata',
    name: 'Bina Kata',
    desc: 'Leret huruf dan bina seberapa banyak perkataan Melayu sebelum masa tamat.',
    url: 'https://nullifye.github.io/warga-games/bina-kata/',
    icon: 'icons/bina-kata.svg',
    category: 'kata',
    tags: ['Harian', 'Perkataan', 'Leret', 'Bermasa'],
    status: 'live',
    added: '2026-12-01',
  },
  {
    id: 'kejar-lapan',
    name: 'Kejar Lapan',
    desc: 'Pecut ke destinasi sebelum pukul 8:00.',
    url: 'https://nullifye.github.io/warga-games/kejar-lapan/',
    icon: 'icons/kejar-lapan.svg',
    category: 'arked',
    tags: ['Harian', 'Refleks', 'Kampus', '3D'],
    status: 'live',
    added: '2026-11-18',
  },
  {
    id: '2048',
    name: '2048',
    desc: 'Gabungkan nombor hingga mencapai 2048.',
    url: 'https://nullifye.github.io/warga-games/2048/',
    icon: 'icons/2048.svg',
    category: 'teka-teki',
    tags: ['Nombor', 'Klasik', 'Santai'],
    status: 'live',
    added: '2026-11-21',
  },
  {
    id: 'blok',
    name: 'Susun Blok',
    desc: 'Susun kepingan dan lengkapkan baris atau lajur.',
    url: 'https://nullifye.github.io/warga-games/blok/',
    icon: 'icons/blok.svg',
    category: 'teka-teki',
    tags: ['Susun', 'Strategi', 'Santai'],
    status: 'live',
    added: '2026-11-21',
  },
  {
    id: 'memori',
    name: 'Memori',
    desc: 'Cari pasangan kad sebelum masa tamat.',
    url: 'https://nullifye.github.io/warga-games/memori/',
    icon: 'icons/memori.svg',
    category: 'minda',
    tags: ['Ingatan', 'Kad', 'Bermasa'],
    status: 'live',
    added: '2026-11-21',
  },
  {
    id: 'congkak',
    name: 'Congkak',
    desc: 'Agih guli dan penuhkan rumah anda sebelum lawan.',
    url: 'https://nullifye.github.io/warga-games/congkak/',
    icon: 'icons/congkak.svg',
    category: 'tradisional',
    tags: ['Lawan AI', 'Dalam Talian', '3D'],
    status: 'live',
    added: '2026-11-24',
  },
  {
    id: '9balls',
    name: '9-Ball',
    desc: 'Pukul bola mengikut urutan dan masukkan bola 9 untuk menang.',
    url: 'https://nullifye.github.io/warga-games/9balls/',
    icon: 'icons/9balls.svg',
    category: 'sukan',
    tags: ['Lawan AI', '2 Pemain', 'Fizik'],
    status: 'live',
    added: '2026-11-25',
  },
  {
    id: 'raja-ping-pong',
    name: 'Raja Ping Pong',
    desc: 'Tewaskan tujuh lawan, setiap seorang dengan gaya sendiri, dan rebut takhta.',
    url: 'https://nullifye.github.io/warga-games/raja-ping-pong/',
    icon: 'icons/raja-ping-pong.svg',
    category: 'sukan',
    tags: ['Harian', 'Lawan AI', 'Refleks', '3D'],
    status: 'live',
    added: '2026-11-30',
  },
  {
    id: 'pemadam',
    name: 'Pemadam',
    desc: 'Jentik pemadam anda supaya mendarat di atas pemadam lawan.',
    url: 'https://nullifye.github.io/warga-games/pemadam/',
    icon: 'icons/pemadam.svg',
    category: 'tradisional',
    tags: ['Lawan AI', 'Fizik', '3D'],
    status: 'live',
    added: '2026-11-25',
  },
  {
    id: 'karom',
    name: 'Karom',
    desc: 'Jentik striker dan masukkan buah anda ke lubang penjuru.',
    url: 'https://nullifye.github.io/warga-games/karom/',
    icon: 'icons/karom.svg',
    category: 'tradisional',
    tags: ['Lawan AI', '2 Pemain', 'Fizik'],
    status: 'live',
    added: '2026-12-03',
  },
  {
    id: 'catur',
    name: 'Catur',
    desc: 'Main catur dalam talian dengan jam, atau lawan AI dalam 3D.',
    url: 'https://nullifye.github.io/warga-games/catur/',
    icon: 'icons/catur.svg',
    category: 'minda',
    tags: ['Dalam Talian', 'Lawan AI', '3D'],
    status: 'live',
    added: '2026-12-18',
  },
  {
    id: 'congak',
    name: 'Congak Matematik',
    desc: 'Kira di kepala dan jawab secepat mungkin di papan hitam.',
    url: 'https://nullifye.github.io/warga-games/congak/',
    icon: 'icons/congak.svg',
    category: 'minda',
    tags: ['Harian', 'Matematik', 'Kira Pantas', 'Bermasa'],
    status: 'live',
    added: '2026-11-26',
  },
  {
    id: 'letup-letup',
    name: 'Letup-Letup',
    desc: 'Sejajarkan tiga burung sama warna sebelum kelas penuh.',
    url: 'https://nullifye.github.io/warga-games/letup-letup/',
    icon: 'icons/letup-letup.svg',
    category: 'teka-teki',
    tags: ['Harian', 'Padan 3', 'Refleks', 'Warna'],
    status: 'live',
    added: '2026-11-26',
  },
  {
    id: 'sudoku',
    name: 'Sudoku',
    desc: 'Isi setiap baris, lajur dan kotak dengan 1 hingga 9, tanpa meneka.',
    url: 'https://nullifye.github.io/warga-games/sudoku/',
    icon: 'icons/sudoku.svg',
    category: 'teka-teki',
    tags: ['Harian', 'Nombor', 'Logik', 'Empat Tahap'],
    status: 'live',
    added: '2026-12-02',
  },
  {
    id: 'jalan',
    name: 'Jalan Pulang',
    desc: 'Jalan ke rumah yang penuh helah. Setiap kali mati, helahnya bertukar!',
    url: 'https://nullifye.github.io/warga-games/jalan/',
    icon: 'icons/jalan.svg',
    category: 'arked',
    tags: ['Harian', 'Platform', 'Helah', 'Mencabar'],
    status: 'live',
    added: '2026-11-29',
  },
  {
    id: 'uji-minda',
    name: 'Uji Minda',
    desc: 'Ujian IQ: 20 soalan, 8 domain kognitif, 10 minit.',
    url: 'https://nullifye.github.io/warga-games/uji-minda/',
    icon: 'icons/uji-minda.svg',
    category: 'minda',
    tags: ['Harian', 'IQ', 'Logik', 'Bermasa'],
    status: 'live',
    added: '2026-11-30',
  },
  {
    id: 'teka-negara',
    name: 'Teka Negara',
    desc: 'Namakan negara yang bercahaya pada glob 3D sebelum masa tamat.',
    url: 'https://nullifye.github.io/warga-games/teka-negara/',
    icon: 'icons/teka-negara.svg',
    category: 'minda',
    tags: ['Harian', 'Geografi', 'Glob 3D', 'Bermasa'],
    status: 'live',
    added: '2026-12-04',
  },
  {
    id: 'huffaz-cilik',
    name: 'Huffaz Cilik',
    desc: "Ulang kaji hafazan Juz 'Amma bersama Ustaz atau Ustazah: ujian bertulis dan ujian lisan.",
    url: 'https://nullifye.github.io/warga-games/huffaz-cilik/',
    icon: 'icons/huffaz-cilik.svg',
    category: 'minda',
    tags: ['Harian', 'Al-Quran', 'Hafazan', 'Juz Amma'],
    status: 'live',
    added: '2026-12-07',
  },
  {
    id: 'guru-vokal',
    name: 'Guru Vokal',
    desc: 'Terbangkan burung dengan suara anda: nyanyi tinggi, burung naik; nyanyi rendah, burung turun.',
    url: 'https://nullifye.github.io/warga-games/guru-vokal/',
    icon: 'icons/guru-vokal.svg',
    category: 'arked',
    tags: ['Harian', 'Suara', 'Muzik', 'Mikrofon'],
    status: 'live',
    added: '2026-12-08',
  },
  {
    id: 'cantum',
    name: 'Cantum',
    desc: 'Peta kampus terkoyak jadi kepingan! Seret dan cantumkan supaya pelajar sampai ke Dewan Kuliah.',
    url: 'https://nullifye.github.io/warga-games/cantum/',
    icon: 'icons/cantum.svg',
    category: 'teka-teki',
    tags: ['Platform', 'Logik', 'Kampus'],
    status: 'live',
    added: '2026-12-09',
  },
  {
    id: 'syif-noc',
    name: 'Syif NOC',
    desc: 'Jurutera rangkaian bertugas! Selesaikan tiket subnet, firewall, konfigurasi, kabel dan aduan pengguna.',
    url: 'https://nullifye.github.io/warga-games/syif-noc/',
    icon: 'icons/syif-noc.svg',
    category: 'minda',
    tags: ['Harian', 'Rangkaian', 'IT', 'Bermasa'],
    status: 'live',
    added: '2026-12-09',
  },
  {
    id: 'lif',
    name: 'Lif Fakulti',
    desc: 'Pagi yang sibuk! Hantar semua orang ke tingkat mereka sebelum hilang sabar.',
    url: 'https://nullifye.github.io/warga-games/lif/',
    icon: 'icons/lif.svg',
    category: 'arked',
    tags: ['Harian', 'Strategi', 'Kampus', 'Simulasi'],
    status: 'live',
    added: '2026-11-30',
  },
  {
    id: 'gerai',
    name: 'Gerai Siswa',
    desc: 'Waktu rehat! Siapkan pesanan nasi lemak di dulang dan layan pelanggan sebelum mereka beredar.',
    url: 'https://nullifye.github.io/warga-games/gerai/',
    icon: 'icons/gerai.svg',
    category: 'arked',
    tags: ['Harian', 'Bermasa', 'Kampus', 'Makanan'],
    status: 'live',
    added: '2026-12-05',
  },
  {
    id: 'simulasi-hidup',
    name: 'Hikayat Warga',
    desc: 'Jalani satu kehidupan tahun demi tahun, dan sambung legasi keluarga: lagi panjang legasi, lagi tinggi markah.',
    url: 'https://nullifye.github.io/warga-games/simulasi-hidup/',
    icon: 'icons/simulasi-hidup.svg',
    category: 'simulasi',
    tags: ['Santai', 'Kehidupan', 'Pilihan'],
    status: 'live',
    added: '2026-12-06',
  },
  {
    id: 'silang-kata',
    name: 'Silang Kata',
    desc: 'Isi petak silang kata dengan istilah kampus dan budaya.',
    url: null,
    icon: 'icons/silang-kata.svg',
    category: 'kata',
    tags: ['Perkataan', 'Budaya'],
    status: 'soon',
    added: '2026-11-17',
  },
];

// The host the games in this repo's account are published on. While developing, a game on
// this host is opened from the local dev server instead (tools/dev-server.mjs).
const HOME_HOST = 'nullifye.github.io';

/** Problems with one catalogue entry, as strings; empty when it's valid. */
export function gameProblems(g) {
  const out = [];
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(g.id ?? '')) out.push('id must be a lowercase slug');
  if (!g.name?.trim()) out.push('name is required');
  if (!g.desc?.trim()) out.push('desc is required');
  if (!['live', 'soon'].includes(g.status)) out.push("status must be 'live' or 'soon'");
  if (!/^\d{4}-\d{2}-\d{2}$/.test(g.added ?? '') || Number.isNaN(Date.parse(g.added))) out.push('added must be a date, YYYY-MM-DD');
  if (!g.icon?.startsWith('icons/')) out.push('icon must be in icons/');
  if (!CATEGORIES.some((c) => c.id === g.category)) out.push(`category must be one of ${CATEGORIES.map((c) => c.id).join(', ')}`);
  if (!Array.isArray(g.tags) || g.tags.filter((t) => t !== 'Harian').length > 3) out.push('tags: up to 3 shown (besides Harian)');
  if (g.status === 'live') {
    let url = null;
    try {
      url = new URL(g.url);
    } catch {
      /* reported below */
    }
    if (url?.protocol !== 'https:') out.push('a live game needs an https url');
  }
  return out;
}

/**
 * The address to open a game at: its url with ?dari=arked (so it shows a back-to-Arked
 * button). On the dev server, a game on HOME_HOST is served from this origin instead.
 */
export function launchUrl(game, here = globalThis.location) {
  let url = new URL(game.url);
  if (url.hostname === HOME_HOST && here?.hostname && here.hostname !== HOME_HOST) {
    url = new URL(url.pathname + url.search, here.origin);
  }
  url.searchParams.set('dari', 'arked');
  return url.href;
}
