// Objective-C++ Godot 4 GDExtension singleton bridge for CueLabStoreIOS (StoreKit 2 + ATT + GoogleMobileAds + UMP).
// Compiled via `godot-cpp` into `bin/libcuelabstore.ios.{template_debug,template_release}.xcframework` during `ios-prod` builds.
// Resolves `CueLabStoreIOS` dynamically at runtime via NSClassFromString so the GDExtension has zero link dependency on Swift/AdMob.

#import <Foundation/Foundation.h>
#include <gdextension_interface.h>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/core/class_db.hpp>

@protocol CueLabStoreIOSBridgeProtocol <NSObject>
+ (instancetype)shared;
- (void)configureWithEmitter:(void (^)(NSString *kind, NSString *payload))emitter;
- (void)startWithInterstitialId:(NSString *)interstitialId rewardedId:(NSString *)rewardedId;
- (int64_t)firstInstallTime;
- (void)buy:(NSString *)productId;
- (void)restore:(NSString *)requestId;
- (BOOL)showAd:(NSString *)kind;
@optional
- (NSInteger)currentAdSeq;
- (BOOL)adBusy;
@required
- (void)preloadAd:(NSString *)kind;
- (BOOL)privacyOptionsRequired;
- (void)showPrivacyOptions;
@end

static id<CueLabStoreIOSBridgeProtocol> get_store_ios() {
    Class cls = NSClassFromString(@"CueLabStoreIOS");
    if (!cls || ![cls respondsToSelector:@selector(shared)]) {
        return nil;
    }
    return [(id)cls shared];
}

namespace godot {

class CueLabStorePlugin : public Object {
    GDCLASS(CueLabStorePlugin, Object);

    static CueLabStorePlugin *instance;

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("start", "interstitial_id", "rewarded_id"), &CueLabStorePlugin::start);
        ClassDB::bind_method(D_METHOD("firstInstallTime"), &CueLabStorePlugin::first_install_time);
        ClassDB::bind_method(D_METHOD("buy", "product_id"), &CueLabStorePlugin::buy);
        ClassDB::bind_method(D_METHOD("restore", "request_id"), &CueLabStorePlugin::restore);
        ClassDB::bind_method(D_METHOD("showAd", "kind"), &CueLabStorePlugin::show_ad);
        ClassDB::bind_method(D_METHOD("preloadAd", "kind"), &CueLabStorePlugin::preload_ad);
        ClassDB::bind_method(D_METHOD("adSeq"), &CueLabStorePlugin::ad_seq);
        ClassDB::bind_method(D_METHOD("adBusy"), &CueLabStorePlugin::ad_busy);
        ClassDB::bind_method(D_METHOD("privacyOptionsRequired"), &CueLabStorePlugin::privacy_options_required);
        ClassDB::bind_method(D_METHOD("showPrivacyOptions"), &CueLabStorePlugin::show_privacy_options);
        ADD_SIGNAL(MethodInfo("store_event", PropertyInfo(Variant::STRING, "kind"), PropertyInfo(Variant::STRING, "payload")));
    }

public:
    CueLabStorePlugin() {
        instance = this;
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        if (store != nil) {
            [store configureWithEmitter:^(NSString *kind, NSString *payload) {
                if (instance != nullptr) {
                    instance->call_deferred("emit_signal", "store_event",
                        String::utf8(kind ? [kind UTF8String] : ""),
                        String::utf8(payload ? [payload UTF8String] : ""));
                }
            }];
        }
    }

    ~CueLabStorePlugin() {
        if (instance == this) {
            instance = nullptr;
        }
    }

    void start(const String &interstitial_id, const String &rewarded_id) {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        if (store == nil) return;
        [store startWithInterstitialId:[NSString stringWithUTF8String:interstitial_id.utf8().get_data()]
                            rewardedId:[NSString stringWithUTF8String:rewarded_id.utf8().get_data()]];
    }

    int64_t first_install_time() {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        return store != nil ? [store firstInstallTime] : 0;
    }

    void buy(const String &product_id) {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        if (store == nil) return;
        [store buy:[NSString stringWithUTF8String:product_id.utf8().get_data()]];
    }

    void restore(const String &request_id) {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        if (store == nil) return;
        [store restore:[NSString stringWithUTF8String:request_id.utf8().get_data()]];
    }

    bool show_ad(const String &kind) {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        return store != nil ? (bool)[store showAd:[NSString stringWithUTF8String:kind.utf8().get_data()]] : false;
    }

    // the number of the last ad showAd started, and whether one is opening or up (fix brief 24 Dec §1)
    int64_t ad_seq() {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        return (store != nil && [store respondsToSelector:@selector(currentAdSeq)]) ? (int64_t)[store currentAdSeq] : -1;
    }

    bool ad_busy() {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        return (store != nil && [store respondsToSelector:@selector(adBusy)]) ? (bool)[store adBusy] : false;
    }

    void preload_ad(const String &kind) {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        if (store == nil) return;
        [store preloadAd:[NSString stringWithUTF8String:kind.utf8().get_data()]];
    }

    bool privacy_options_required() {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        return store != nil ? (bool)[store privacyOptionsRequired] : false;
    }

    void show_privacy_options() {
        id<CueLabStoreIOSBridgeProtocol> store = get_store_ios();
        if (store == nil) return;
        [store showPrivacyOptions];
    }
};

CueLabStorePlugin *CueLabStorePlugin::instance = nullptr;
static CueLabStorePlugin *cuelab_store_singleton = nullptr;

void initialize_cuelabstore(ModuleInitializationLevel p_level) {
    if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
        return;
    }
    ClassDB::register_class<CueLabStorePlugin>();
    if (get_store_ios() != nil && cuelab_store_singleton == nullptr) {
        cuelab_store_singleton = memnew(CueLabStorePlugin);
        Engine::get_singleton()->register_singleton("CueLabStore", cuelab_store_singleton);
    }
}

void uninitialize_cuelabstore(ModuleInitializationLevel p_level) {
    if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
        return;
    }
    if (cuelab_store_singleton != nullptr) {
        Engine::get_singleton()->unregister_singleton("CueLabStore");
        memdelete(cuelab_store_singleton);
        cuelab_store_singleton = nullptr;
    }
}

} // namespace godot

extern "C" {
GDExtensionBool GDE_EXPORT cuelabstore_library_init(
    GDExtensionInterfaceGetProcAddress p_get_proc_address,
    const GDExtensionClassLibraryPtr p_library,
    GDExtensionInitialization *r_initialization
) {
    godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
    init_obj.register_initializer(godot::initialize_cuelabstore);
    init_obj.register_terminator(godot::uninitialize_cuelabstore);
    init_obj.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return init_obj.init();
}
}
