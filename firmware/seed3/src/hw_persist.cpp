#include "hw_persist.h"
#include <cstring>
#include "hw_config.h"
#include "sys/dma.h"

using namespace daisy;

namespace btp
{

// ---------------------------------------------------------------------------
uint32_t QspiGraphStore::Offset(int idx) const
{
    return hwcfg::kGraphStoreOffset + static_cast<uint32_t>(idx) * hwcfg::kGraphRecordBytes;
}

bool QspiGraphStore::Read(int idx, StoredGraphHeader* h, char* json, size_t cap)
{
    if(idx < 0 || idx >= EffectBank::kCustomCount || !qspi_)
        return false;
    uint8_t* base = static_cast<uint8_t*>(qspi_->GetData(Offset(idx)));
    // The memory-mapped region is cached; make sure we see what was programmed.
    dsy_dma_invalidate_cache_for_buffer(base, hwcfg::kGraphRecordBytes);
    StoredGraphHeader hdr;
    std::memcpy(&hdr, base, sizeof hdr);
    if(hdr.magic != StoredGraphHeader::kMagic || hdr.len == 0 || hdr.len > kMaxGraphJson)
        return false;
    if(h)
        *h = hdr;
    if(json)
    {
        if(cap < hdr.len)
            return false;
        std::memcpy(json, base + sizeof hdr, hdr.len);
    }
    return true;
}

bool QspiGraphStore::Write(int idx, const StoredGraphHeader& h, const char* json, size_t len)
{
    if(idx < 0 || idx >= EffectBank::kCustomCount || !qspi_ || len > kMaxGraphJson)
        return false;
    // One record = header + JSON in a 256-byte-aligned scratch image; the
    // sectors are erased first (libDaisy's Write programs pages, it does not erase).
    static uint8_t image[sizeof(StoredGraphHeader) + kMaxGraphJson + 256];
    std::memset(image, 0xFF, sizeof image);
    std::memcpy(image, &h, sizeof h);
    std::memcpy(image + sizeof h, json, len);
    const uint32_t bytes = (static_cast<uint32_t>(sizeof h + len) + 255u) & ~255u;
    const uint32_t off   = Offset(idx);
    if(qspi_->Erase(off, off + hwcfg::kGraphRecordBytes) != QSPIHandle::Result::OK)
        return false;
    if(qspi_->Write(off, bytes, image) != QSPIHandle::Result::OK)
        return false;
    dsy_dma_invalidate_cache_for_buffer(static_cast<uint8_t*>(qspi_->GetData(off)), hwcfg::kGraphRecordBytes);
    return true;
}

bool QspiGraphStore::Erase(int idx)
{
    if(idx < 0 || idx >= EffectBank::kCustomCount || !qspi_)
        return false;
    const uint32_t off = Offset(idx);
    const bool     ok  = qspi_->Erase(off, off + hwcfg::kGraphRecordBytes) == QSPIHandle::Result::OK;
    dsy_dma_invalidate_cache_for_buffer(static_cast<uint8_t*>(qspi_->GetData(off)), hwcfg::kGraphRecordBytes);
    return ok;
}

// ---------------------------------------------------------------------------
void HwPersist::Init(DaisySeed& hw)
{
    static PersistentStorage<PedalSettings> storage(hw.qspi);
    storage_ = &storage;
    storage_->Init(PedalSettings::Factory(), hwcfg::kSettingsOffset);
    graphs_.Init(hw.qspi);
}

const PedalSettings& HwPersist::Load()
{
    return storage_->GetSettings();
}

void HwPersist::Save(const PedalSettings& s)
{
    storage_->GetSettings() = s;
    storage_->Save(); // only erases/programs when the struct actually changed
}

} // namespace btp
