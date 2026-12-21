// CueKeychain: the iPhone Keychain, for Cue Lab's online account (round 47).
// The Keychain stays when the app is deleted, so a reinstall gets the same account back with no password or code.
// Items are this app's own (the default access group), readable after the first unlock. They are not synced by
// iCloud Keychain, but like the app's files they go into the phone's encrypted backups and so move to a new
// phone restored from one. (Apple does not promise that Keychain items outlive the app; today they do.)
// Built only for iOS; on other platforms register_cue_keychain does nothing and the class does not exist.
#ifdef __APPLE__
#include <TargetConditionals.h>
#endif

#if defined(__APPLE__) && TARGET_OS_IOS
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/variant.hpp>

using namespace godot;

static const CFStringRef CUE_KEYCHAIN_SERVICE = CFSTR("com.holadmex.cuelab.account");

class CueKeychain : public RefCounted {
	GDCLASS(CueKeychain, RefCounted);

	// The item's identity: a generic password of this service under `key`. The caller releases it.
	static CFMutableDictionaryRef item(const String &key) {
		CFMutableDictionaryRef q = CFDictionaryCreateMutable(kCFAllocatorDefault, 0,
				&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFDictionarySetValue(q, kSecClass, kSecClassGenericPassword);
		CFDictionarySetValue(q, kSecAttrService, CUE_KEYCHAIN_SERVICE);
		CFStringRef account = CFStringCreateWithCString(kCFAllocatorDefault, key.utf8().get_data(), kCFStringEncodingUTF8);
		if (account != nullptr) {
			CFDictionarySetValue(q, kSecAttrAccount, account);
			CFRelease(account);
		}
		CFDictionarySetValue(q, kSecAttrSynchronizable, kCFBooleanFalse);
		return q;
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("read", "key"), &CueKeychain::read);
		ClassDB::bind_method(D_METHOD("write", "key", "value"), &CueKeychain::write);
		ClassDB::bind_method(D_METHOD("erase", "key"), &CueKeychain::erase);
	}

public:
	// The stored text, "" when there is none, or null while the phone is locked (before the first unlock after a
	// restart), so that is not taken for "no account". Any other error is logged and read as none, so a phone
	// whose Keychain never works can still make an account (second review).
	Variant read(const String &key) {
		CFMutableDictionaryRef q = item(key);
		CFDictionarySetValue(q, kSecReturnData, kCFBooleanTrue);
		CFDictionarySetValue(q, kSecMatchLimit, kSecMatchLimitOne);
		CFTypeRef out = nullptr;
		OSStatus st = SecItemCopyMatching(q, &out);
		CFRelease(q);
		if (st != errSecSuccess || out == nullptr) {
			if (out != nullptr) {
				CFRelease(out);
			}
			if (st == errSecInteractionNotAllowed) {
				return Variant();
			}
			if (st != errSecItemNotFound) {
				UtilityFunctions::push_warning("CueKeychain read failed: OSStatus ", (int64_t)st);
			}
			return Variant(String());
		}
		Variant text = String();
		if (CFGetTypeID(out) == CFDataGetTypeID()) {
			CFDataRef data = (CFDataRef)out;
			text = String::utf8((const char *)CFDataGetBytePtr(data), (int64_t)CFDataGetLength(data));
		}
		CFRelease(out);
		return text;
	}

	// Stores `value` under `key`, replacing what was there. True when it is stored.
	bool write(const String &key, const String &value) {
		CharString bytes = value.utf8();
		CFDataRef data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)bytes.get_data(), (CFIndex)bytes.length());
		if (data == nullptr) {
			return false;
		}
		CFMutableDictionaryRef q = item(key);
		CFMutableDictionaryRef change = CFDictionaryCreateMutable(kCFAllocatorDefault, 0,
				&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFDictionarySetValue(change, kSecValueData, data);
		CFDictionarySetValue(change, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlock);
		OSStatus st = SecItemUpdate(q, change);
		if (st == errSecItemNotFound) {
			CFDictionarySetValue(q, kSecValueData, data);
			CFDictionarySetValue(q, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlock);
			st = SecItemAdd(q, nullptr);
		}
		CFRelease(change);
		CFRelease(q);
		CFRelease(data);
		if (st != errSecSuccess) {
			UtilityFunctions::push_warning("CueKeychain write failed: OSStatus ", (int64_t)st);
		}
		return st == errSecSuccess;
	}

	// Removes the item. True when it is gone (or was never there).
	bool erase(const String &key) {
		CFMutableDictionaryRef q = item(key);
		OSStatus st = SecItemDelete(q);
		CFRelease(q);
		return st == errSecSuccess || st == errSecItemNotFound;
	}
};

void register_cue_keychain() {
	GDREGISTER_CLASS(CueKeychain);
}

#else

void register_cue_keychain() {}

#endif
