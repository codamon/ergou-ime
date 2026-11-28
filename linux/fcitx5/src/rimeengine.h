/*
 * SPDX-FileCopyrightText: 2017~2017 CSSlayer <wengxt@gmail.com>
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#ifndef _FCITX_RIMEENGINE_H_
#define _FCITX_RIMEENGINE_H_

#include "rimesession.h"
#include "rimestate.h"
#include <cstdint>
#include <fcitx-config/configuration.h>
#include <fcitx-config/iniparser.h>
#include <fcitx-utils/event.h>
#include <fcitx-utils/eventdispatcher.h>
#include <fcitx-utils/handlertable_details.h>
#include <fcitx-utils/i18n.h>
#include <fcitx-utils/library.h>
#include <fcitx-utils/log.h>
#include <fcitx/action.h>
#include <fcitx/addonfactory.h>
#include <fcitx/addonmanager.h>
#include <fcitx/icontheme.h>
#include <fcitx/inputcontextproperty.h>
#include <fcitx/inputmethodengine.h>
#include <fcitx/instance.h>
#include <fcitx/menu.h>
#include <memory>
#include <rime_api.h>
#include <string>
#include <unordered_map>

#include "ergouconfig.h"
#ifndef FCITX_RIME_NO_DBUS
#include "rimeservice.h"
#endif

namespace fcitx {

class RimeState;

enum class SharedStatePolicy { FollowGlobalConfig, All, Program, No };

FCITX_CONFIG_ENUM_NAME_WITH_I18N(SharedStatePolicy,
                                 N_("跟随全局设置"), N_("所有程序共用"),
                                 N_("每个程序各自一份"), N_("每个输入框各自一份"));

enum class PreeditMode { No, ComposingText, CommitPreview };

FCITX_CONFIG_ENUM_NAME_WITH_I18N(PreeditMode, N_("不显示"),
                                 N_("正在输入的编码"), N_("预览要上屏的文字"))

// ---- 二狗's own settings (ergouconfig.h writes the Rime files from them) ----
enum class ErgouScheme { Pinyin, Wubi };
FCITX_CONFIG_ENUM_NAME_WITH_I18N(ErgouScheme, N_("拼音"), N_("五笔拼音混输"));

enum class ErgouShuangpin { None, Xiaohe, Ziranma, Microsoft };
FCITX_CONFIG_ENUM_NAME_WITH_I18N(ErgouShuangpin, N_("全拼"), N_("小鹤双拼"),
                                 N_("自然码双拼"), N_("微软双拼"));

enum class ErgouEmoji { Auto, On, Off };
FCITX_CONFIG_ENUM_NAME_WITH_I18N(ErgouEmoji, N_("拼音开、五笔关"), N_("开"),
                                 N_("关"));

enum class ErgouShift { Both, Left, Right, Off };
FCITX_CONFIG_ENUM_NAME_WITH_I18N(ErgouShift, N_("左右 Shift"), N_("左 Shift"),
                                 N_("右 Shift"), N_("不用 Shift"));

FCITX_CONFIGURATION(
    RimeEngineConfig,
    OptionWithAnnotation<ErgouScheme, ErgouSchemeI18NAnnotation> scheme{
        this, "Scheme", _("输入方式"), ErgouScheme::Pinyin};
    OptionWithAnnotation<ErgouShuangpin, ErgouShuangpinI18NAnnotation> shuangpin{
        this, "Shuangpin", _("拼音方案（只用拼音时）"), ErgouShuangpin::None};
    Option<int, IntConstrain> pageSize{this, "PageSize", _("每页候选数"), 5,
                                       IntConstrain(3, 9)};
    OptionWithAnnotation<ErgouShift, ErgouShiftI18NAnnotation> shiftKey{
        this, "ShiftKey", _("中英切换键"), ErgouShift::Both};
    Option<bool> mixedEnglish{this, "MixedEnglish",
                              _("中英混输（打 github 出 GitHub）"), true};
    OptionWithAnnotation<ErgouEmoji, ErgouEmojiI18NAnnotation> emoji{
        this, "Emoji", _("emoji 和符号候选"), ErgouEmoji::Auto};
    Option<bool> selectCharacter{this, "SelectCharacter",
                                 _("以词定字（[ 取第一个字，] 取最后一个）"), true};
    Option<bool> learning{this, "Learning", _("自动调频（常用的排前面）"), true};
    Option<bool> typo{this, "Typo", _("拼音容错（shagnhai → 上海）"), true};
    Option<bool> fuzzyZhZ{this, "FuzzyZhZ", _("模糊音 z = zh"), true};
    Option<bool> fuzzyChC{this, "FuzzyChC", _("模糊音 c = ch"), true};
    Option<bool> fuzzyShS{this, "FuzzyShS", _("模糊音 s = sh"), true};
    Option<bool> fuzzyNL{this, "FuzzyNL", _("模糊音 n = l"), true};
    Option<bool> fuzzyEnEng{this, "FuzzyEnEng", _("模糊音 en = eng"), true};
    Option<bool> fuzzyInIng{this, "FuzzyInIng", _("模糊音 in = ing"), true};
    Option<bool> fuzzyAnAng{this, "FuzzyAnAng", _("模糊音 an = ang"), false};
    Option<bool> fuzzyFH{this, "FuzzyFH", _("模糊音 f = h"), false};
    Option<bool> fuzzyRL{this, "FuzzyRL", _("模糊音 r = l"), false};
    Option<bool> wubiCorrection{this, "WubiCorrection", _("五笔纠错候选"), true};
    Option<bool> autoCommit{this, "AutoCommit", _("五笔四码唯一自动上屏"), false};
    Option<bool> autoCommitStrict{this, "AutoCommitStrict",
                                  _("自动上屏只在没有更长的词时"), false};
    OptionWithAnnotation<PreeditMode, PreeditModeI18NAnnotation> preeditMode{
        this, "PreeditMode", _("输入框里显示"),
        isAndroid() ? PreeditMode::No : PreeditMode::ComposingText};
    Option<SharedStatePolicy> sharedStatePolicy{
        this, "InputState", _("中英状态的共用范围"), SharedStatePolicy::All};
    Option<bool> preeditCursorPositionAtBeginning{
        this, "PreeditCursorPositionAtBeginning",
        _("嵌入的编码把光标固定在开头"), !isAndroid()};
    Option<bool> commitWhenDeactivate{
        this, "Commit when deactivate",
        _("切走输入法时上屏正在输入的内容"), true};
    ExternalOption userDataDir{
        this, "UserDataDir", _("打开用户数据目录"),
        stringutils::concat(
            "xdg-open \"",
            stringutils::replaceAll(
                stringutils::joinPath(StandardPath::global().userDirectory(
                                          StandardPath::Type::PkgData),
                                      "ergou"),
                "\"", "\"\"\""),
            "\"")};
#ifdef FCITX_RIME_LOAD_PLUGIN
    Option<bool> autoloadPlugins{this, "AutoloadPlugins",
                                 _("自动加载可用的 librime 插件"),
                                 false};
    Option<std::vector<std::string>> plugins{this, "Plugins", _("插件"),
                                             std::vector<std::string>()};
    Option<std::vector<std::string>> modules{this, "Modules", _("模块"),
                                             std::vector<std::string>()};
#endif
);

class RimeOptionAction : public Action {
public:
    // This is used to save the option when we need to release the session.
    virtual std::optional<std::string> snapshotOption(InputContext *ic) = 0;
};

class RimeEngine final : public InputMethodEngineV2 {
public:
    RimeEngine(Instance *instance);
    ~RimeEngine();
    Instance *instance() { return instance_; }
    void activate(const InputMethodEntry &entry,
                  InputContextEvent &event) override;
    void deactivate(const InputMethodEntry &entry,
                    InputContextEvent &event) override;
    void keyEvent(const InputMethodEntry &entry, KeyEvent &keyEvent) override;
    void reloadConfig() override;
    void reset(const InputMethodEntry &entry,
               InputContextEvent &event) override;
    void save() override;
    auto &factory() { return factory_; }

    const Configuration *getConfig() const override { return &config_; }
    void setConfig(const RawConfig &config) override {
        config_.load(config, true);
        safeSaveAsIni(config_, "conf/ergou.conf");
        updateConfig();
    }
    void setSubConfig(const std::string &path, const RawConfig &) override;
    void updateConfig();

    std::string subMode(const InputMethodEntry &, InputContext &) override;
    std::string subModeIconImpl(const InputMethodEntry &,
                                InputContext &) override;
    std::string subModeLabelImpl(const InputMethodEntry &,
                                 InputContext &) override;
    const RimeEngineConfig &config() const { return config_; }

    ergou::Settings ergouSettings() const;

    rime_api_t *api() { return api_; }
    const auto &appOptions() const { return appOptions_; }

    void rimeStart(bool fullcheck);

    RimeState *state(InputContext *ic);
    RimeSessionPool &sessionPool() { return sessionPool_; }

#ifndef FCITX_RIME_NO_DBUS
    FCITX_ADDON_DEPENDENCY_LOADER(dbus, instance_->addonManager());
#endif

    void blockNotificationFor(uint64_t usec);
    const auto &schemas() const { return schemas_; }
    const auto &optionActions() const { return optionActions_; };

private:
    static void rimeNotificationHandler(void *context_object,
                                        RimeSessionId session_id,
                                        const char *message_type,
                                        const char *message_value);

    void deploy();
    void sync();
    void updateSchemaMenu();
    void updateActionsForSchema(const std::string &schema);
    void notify(RimeSessionId session, const std::string &type,
                const std::string &value);
    void releaseAllSession(const bool snapshot = false);
    void updateAppOptions();
    void refreshStatusArea(InputContext &ic);
    void refreshStatusArea(RimeSessionId session);
    void updateStatusArea(RimeSessionId session);
    void refreshSessionPoolPolicy();
    PropertyPropagatePolicy getSharedStatePolicy();

    bool constructed_ = false;
    std::string sharedDataDir_;
    IconTheme theme_;
    Instance *instance_;
    EventDispatcher eventDispatcher_;
    rime_api_t *api_;
    static bool firstRun_;
    uint64_t blockNotificationBefore_ = 0;
    uint64_t lastKeyEventTime_ = 0;
    FactoryFor<RimeState> factory_;

    std::unique_ptr<Action> imAction_;
    SimpleAction separatorAction_;
    SimpleAction deployAction_;
    SimpleAction syncAction_;

    RimeEngineConfig config_;
    std::unordered_map<std::string, std::unordered_map<std::string, bool>>
        appOptions_;

    FCITX_ADDON_DEPENDENCY_LOADER(notifications, instance_->addonManager());

    std::unordered_set<std::string> schemas_;
    std::list<SimpleAction> schemActions_;
    std::unordered_map<std::string,
                       std::list<std::unique_ptr<RimeOptionAction>>>
        optionActions_;
    Menu schemaMenu_;
#ifdef FCITX_RIME_LOAD_PLUGIN
    std::unordered_map<std::string, Library> pluginPool_;
#endif
    std::unique_ptr<HandlerTableEntry<EventHandler>> globalConfigReloadHandle_;

#ifndef FCITX_RIME_NO_DBUS
    RimeService service_{this};
#endif
    RimeSessionPool sessionPool_;
};

class RimeEngineFactory : public AddonFactory {
public:
    AddonInstance *create(AddonManager *manager) override {
        // No translation catalogue: the messages are written in Chinese.
        return new RimeEngine(manager->instance());
    }
};
} // namespace fcitx

FCITX_DECLARE_LOG_CATEGORY(rime);

#define RIME_DEBUG() FCITX_LOGC(rime, Debug)
#define RIME_ERROR() FCITX_LOGC(rime, Error)

#endif // _FCITX_RIMEENGINE_H_
