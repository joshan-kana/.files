import QtQuick
import QtTest
import "../../modules/desktop/hyprland/shell/qml/SceneProfiles.js" as Profiles

TestCase {
    name: "SceneProfiles"

    function test_appearanceValues() {
        const appearance = {};
        for (const key of Profiles.appearanceKeys)
            appearance[key] = key === "atmosphereMode" ? "aurora" : key === "screenEffectsEnabled" ? ({
                    vhs: false,
                    crt: false,
                    glitch: false,
                    monochrome: false
                }) : false;
        appearance.wallpaperSpectrumEnabled = true;
        const profile = {
            name: "Focus",
            appearance: appearance,
            animations: false,
            silent: true,
            presentation: false
        };
        verify(Profiles.validProfile(profile));
        const values = Profiles.appearanceValues(profile);
        compare(values.wallpaperSpectrumEnabled, true);
        compare(values.musicReactiveEnabled, false);
        compare(values.atmosphereMode, "aurora");
        compare(Profiles.cleanProfiles([profile, profile]).length, 1);

        const library = {
            items: [profile]
        };
        verify(Profiles.validLibrary(library));
        verify(!Profiles.validLibrary({
            items: [profile, profile]
        }));
    }
}
