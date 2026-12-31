// Exercise the actual signed bundle through CFPlugIn without initializing a
// driver, attaching to the HAL, or touching the system plug-in directory.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <cstdio>
#include <cstring>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(nullptr, reinterpret_cast<const UInt8 *>(argv[1]),
                                                           std::strlen(argv[1]), true);
    if (!url) return 1;
    CFPlugInRef plugin = CFPlugInCreate(nullptr, url);
    CFRelease(url);
    if (!plugin) return 1;

    // The host must be able to find the factory before loading the executable.
    CFUUIDRef factory = CFUUIDCreateFromString(nullptr, CFSTR("69C12FE4-E848-40E2-A384-35CA92999B52"));
    CFArrayRef factories = CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID, plugin);
    const bool found = !CFBundleIsExecutableLoaded(CFPlugInGetBundle(plugin)) &&
                       factory && factories && CFArrayGetCount(factories) == 1 &&
                       CFEqual(CFArrayGetValueAtIndex(factories, 0), factory);
    const bool created = found && CFPlugInInstanceCreate(nullptr, factory, kAudioServerPlugInTypeUUID) != nullptr;
    if (factories) CFRelease(factories);
    if (factory) CFRelease(factory);
    CFRelease(plugin);
    if (!found) std::fprintf(stderr, "StudioPair static HAL factory discovery failed\n");
    else if (!created) std::fprintf(stderr, "StudioPair HAL instance creation failed\n");
    return created ? 0 : 1;
}
