// EkMedia Click iOS - SpringBoard <-> uygulama ajani ortak sabitleri
//
// Haberlesme modeli (sandbox'a takilmaz):
//   SpringBoard istegi, on plandaki uygulamanin KENDI veri kabindaki
//   tmp/ekmc/req.json dosyasina yazar ve EMC_N_REQ Darwin bildirimini atar.
//   Uygulama ajani istegi okur, cevabi tmp/ekmc/res.json'a yazar ve EMC_N_RES atar.
//   Kayit sirasinda ajan yazi/gonder olaylarini tmp/ekmc/evt-*.json olarak birakir (EMC_N_EVT).
//   EMC_N_REC bildiriminin "state" degeri 1 ise akilli kayit suruyor demektir.
#pragma once

#define EMC_N_REQ "com.ekmedia.click.req"
#define EMC_N_RES "com.ekmedia.click.res"
#define EMC_N_EVT "com.ekmedia.click.evt"
#define EMC_N_REC "com.ekmedia.click.rec"

#define EMC_IPC_SUBDIR @"ekmc"
#define EMC_REQ_FILE   @"req.json"
#define EMC_RES_FILE   @"res.json"
#define EMC_EVT_PREFIX @"evt-"

#define EMC_SB_BUNDLE  @"com.apple.springboard"
