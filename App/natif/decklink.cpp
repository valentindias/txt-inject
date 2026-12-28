// Sortie PAL 625i en SDI : image 8 bits 4:2:2 et lignes invisibles 7 à 22 / 320 à 335 portant le télétexte.
#include "Pont.h"
#include "decklink/DeckLinkAPI.h"
#include <atomic>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

extern "C" int dl_liste(char *noms, int taille) {
    noms[0] = 0;
    IDeckLinkIterator *it = CreateDeckLinkIteratorInstance();
    if (!it) return -1;
    int n = 0; IDeckLink *d = nullptr;
    while (it->Next(&d) == S_OK) {
        CFStringRef s = nullptr; char b[256] = "Blackmagic";
        if (d->GetDisplayName(&s) == S_OK && s) { CFStringGetCString(s, b, sizeof b, kCFStringEncodingUTF8); CFRelease(s); }
        IDeckLinkOutput *o = nullptr;                       // les boîtiers de capture seule gardent leur rang, marqués « - »
        bool sortie = d->QueryInterface(IID_IDeckLinkOutput, (void **)&o) == S_OK && o;
        if (o) o->Release();
        std::string l = std::string(sortie ? "+" : "-") + b + "\n";
        if (strlen(noms) + l.size() + 1 < (size_t)taille) strcat(noms, l.c_str());
        d->Release(); n++;
    }
    it->Release();
    return n;
}

namespace {
constexpr int IMAGES = 6, AVANCE = 4, L = 720, H = 576, PAS = 1440;
struct Sortie;
struct Suivi : IDeckLinkVideoOutputCallback {
    Sortie *s;
    explicit Suivi(Sortie *x) : s(x) {}
    HRESULT QueryInterface(REFIID, void **p) override { *p = nullptr; return E_NOINTERFACE; }
    ULONG AddRef() override { return 1; }                   // durée de vie : celle de Sortie
    ULONG Release() override { return 1; }
    HRESULT ScheduledFrameCompleted(IDeckLinkVideoFrame *f, BMDOutputFrameCompletionResult r) override;
    HRESULT ScheduledPlaybackHasStopped() override;
};
struct Sortie {
    IDeckLinkOutput *o = nullptr;
    IDeckLinkMutableVideoFrame *images[IMAGES] = {};
    std::vector<uint32_t> l1, l2;                           // numéros des lignes invisibles utilisables
    std::vector<uint8_t> vbi;
    dl_remplir remplir; void *ctx;
    int64_t suivante = 0;
    std::atomic<int> retards{0};
    std::atomic<bool> fin{false}, arretee{false};
    Suivi suivi{this};
    int lignes() const { return (int)std::min(l1.size(), l2.size()); }
    bool preparer(IDeckLinkMutableVideoFrame *f) {
        void *p = nullptr; IDeckLinkVideoFrameAncillary *a = nullptr;
        if (f->GetBytes(&p) != S_OK || f->GetAncillaryData(&a) != S_OK || !a) return false;
        int n = lignes();
        remplir(ctx, (uint8_t *)p, PAS, vbi.data(), n);
        for (int t = 0; t < 2; t++) for (int i = 0; i < n; i++) {
            void *q = nullptr;
            if (a->GetBufferForVerticalBlankingLine((t ? l2 : l1)[i], &q) == S_OK && q) memcpy(q, vbi.data() + (t * n + i) * PAS, PAS);
        }
        a->Release();
        return true;
    }
    bool programmer(IDeckLinkVideoFrame *f) { return o->ScheduleVideoFrame(f, suivante++ * 1000, 1000, 25000) == S_OK; }
    ~Sortie() {
        for (auto *f : images) if (f) f->Release();
        if (o) o->Release();
    }
};
HRESULT Suivi::ScheduledFrameCompleted(IDeckLinkVideoFrame *f, BMDOutputFrameCompletionResult r) {
    if (s->fin) return S_OK;
    if (r == bmdOutputFrameDisplayedLate || r == bmdOutputFrameDropped) s->retards++;
    for (auto *i : s->images) if (i == f) { s->preparer(i); s->programmer(i); }
    return S_OK;
}
HRESULT Suivi::ScheduledPlaybackHasStopped() { s->arretee = true; return S_OK; }
}

extern "C" void *dl_ouvrir(int rang, dl_remplir remplir, void *ctx, char *erreur, int taille) {
    auto rate = [&](const char *m) -> void * { snprintf(erreur, taille, "%s", m); return nullptr; };
    IDeckLinkIterator *it = CreateDeckLinkIteratorInstance();
    if (!it) return rate("PILOTE");
    IDeckLink *d = nullptr;
    for (int i = 0; it->Next(&d) == S_OK; i++) { if (i == rang) break; d->Release(); d = nullptr; }
    it->Release();
    if (!d) return rate("ABSENT");
    auto *s = new Sortie; s->remplir = remplir; s->ctx = ctx;
    HRESULT q = d->QueryInterface(IID_IDeckLinkOutput, (void **)&s->o);
    d->Release();
    if (q != S_OK || !s->o) { delete s; return rate("SORTIE"); }
    bool pal = false;
    if (s->o->DoesSupportVideoMode(bmdVideoConnectionUnspecified, bmdModePAL, bmdFormat8BitYUV, bmdNoVideoOutputConversion, bmdSupportedVideoModeDefault, nullptr, &pal) != S_OK || !pal) { delete s; return rate("PAL"); }
    if (s->o->EnableVideoOutput(bmdModePAL, bmdVideoOutputVANC) != S_OK) { delete s; return rate("OCCUPE"); }
    auto abandon = [&](const char *m) -> void * { s->o->DisableVideoOutput(); delete s; return rate(m); };
    for (int i = 0; i < IMAGES; i++) {
        IDeckLinkVideoFrameAncillary *a = nullptr;
        if (s->o->CreateVideoFrame(L, H, PAS, bmdFormat8BitYUV, bmdFrameFlagDefault, &s->images[i]) != S_OK) return abandon("IMAGE");
        if (s->o->CreateAncillaryData(bmdFormat8BitYUV, &a) != S_OK || !a) return abandon("VBI");
        if (i == 0) for (uint32_t n = 0; n < 16; n++) {
            void *p = nullptr;
            if (a->GetBufferForVerticalBlankingLine(7 + n, &p) == S_OK && p) s->l1.push_back(7 + n);
            p = nullptr;
            if (a->GetBufferForVerticalBlankingLine(320 + n, &p) == S_OK && p) s->l2.push_back(320 + n);
        }
        HRESULT r = s->images[i]->SetAncillaryData(a);
        a->Release();
        if (r != S_OK) return abandon("VBI");
    }
    if (s->lignes() == 0) return abandon("VBI");
    s->vbi.resize(s->lignes() * 2 * PAS);
    s->o->SetScheduledFrameCompletionCallback(&s->suivi);
    for (int i = 0; i < AVANCE; i++) if (!s->preparer(s->images[i]) || !s->programmer(s->images[i])) { s->fin = true; s->o->SetScheduledFrameCompletionCallback(nullptr); return abandon("IMAGE"); }
    if (s->o->StartScheduledPlayback(0, 25000, 1.0) != S_OK) { s->fin = true; s->o->SetScheduledFrameCompletionCallback(nullptr); return abandon("OCCUPE"); }
    return s;
}
extern "C" int dl_lignes(void *p) { return ((Sortie *)p)->lignes(); }
extern "C" int dl_retards(void *p) { return ((Sortie *)p)->retards; }
extern "C" void dl_fermer(void *p) {
    auto *s = (Sortie *)p; s->fin = true;
    s->o->StopScheduledPlayback(0, nullptr, 0);
    for (int i = 0; i < 50 && !s->arretee; i++) { timespec t{0, 10000000}; nanosleep(&t, nullptr); }
    s->o->SetScheduledFrameCompletionCallback(nullptr);
    s->o->DisableVideoOutput();
    delete s;
}
