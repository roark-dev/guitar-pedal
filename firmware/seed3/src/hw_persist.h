#pragma once
// QSPI flash: pedal settings via libDaisy PersistentStorage, custom graph
// records via a GraphStore backed by raw sector erase/program.
#include "daisy_seed.h"
#include "util/PersistentStorage.h"
#include "effect_bank.h"
#include "pedal.h"

namespace btp
{

class QspiGraphStore : public GraphStore
{
  public:
    void Init(daisy::QSPIHandle& qspi) { qspi_ = &qspi; }
    bool Read(int idx, StoredGraphHeader* h, char* json, size_t cap) override;
    bool Write(int idx, const StoredGraphHeader& h, const char* json, size_t len) override;
    bool Erase(int idx) override;

  private:
    uint32_t           Offset(int idx) const;
    daisy::QSPIHandle* qspi_ = nullptr;
};

class HwPersist
{
  public:
    void Init(daisy::DaisySeed& hw);
    const PedalSettings& Load();              // settings from flash (factory on first boot)
    void                 Save(const PedalSettings& s);
    GraphStore&          Graphs() { return graphs_; }

  private:
    daisy::PersistentStorage<PedalSettings>* storage_ = nullptr;
    QspiGraphStore                           graphs_;
};

} // namespace btp
