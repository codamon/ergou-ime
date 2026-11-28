// ergou-ime — Rime user files written from the addon's settings (Linux).
// SPDX-License-Identifier: GPL-3.0-only
//
// The Linux counterpart of ErgouIME/Engine/RimeUserConfig.swift: before every
// deployment the addon writes default.custom.yaml, the *.custom.yaml of our
// schemas and ergou_pinyin_dict.dict.yaml into its own Rime user directory
// (~/.local/share/fcitx5/ergou), from the values chosen in fcitx5's
// configuration window. The directory belongs to 二狗 alone; nothing in it
// is shared with fcitx5-rime.
#ifndef ERGOU_CONFIG_H
#define ERGOU_CONFIG_H

#include <string>
#include <vector>

namespace ergou {

struct Settings {
    bool wubi = false;                     // 五笔拼音混输 instead of 拼音
    std::string shuangpin = "none";        // none, xiaohe, ziranma, microsoft
    std::vector<std::string> fuzzy;        // ids from ergou_tables (zh_z, ...)
    bool typo = true;                      // swapped letters: shagnhai → 上海
    bool wubiCorrection = true;
    bool autoCommit = false;
    bool autoCommitStrict = false;
    bool learning = true;                  // 自动调频
    bool selectCharacter = true;           // 以词定字 [ ]
    int emoji = 0;                         // 0 auto (拼音 on, 五笔 off), 1 on, 2 off
    bool english = true;                   // 中英混输
    int pageSize = 5;
    bool leftShift = true;                 // which Shift switches 中/英
    bool rightShift = true;
};

/// Writes the generated files into `userDir`. `sharedDir` holds our schemas
/// (to find the emoji switch). `keyCorrection`: librime is new enough for
/// enable_correction (see CORRECTION_FROM in ergouconfig.cpp).
/// Returns true if any file changed, i.e. a full deployment is needed.
bool prepare(const std::string &userDir, const std::string &sharedDir,
             const Settings &settings, bool keyCorrection);

/// True for a librime version string ("1.16.1") that handles
/// enable_correction without breaking whole sentences.
bool keyCorrectionWorks(const char *librimeVersion);

/// All fuzzy pinyin ids, in the fixed order of the tables.
const std::vector<std::string> &fuzzyIds();
const std::vector<std::string> &fuzzyDefaults();

} // namespace ergou

#endif
