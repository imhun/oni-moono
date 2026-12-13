using System;
using HarmonyLib;
using OniMoono.Tweaks;
using UnityEngine;

namespace OniMoono.GameTweaks
{
    /// 窗口模式只在内部使用缩放后的渲染目标，游戏自己的分辨率选项仍应保存和读取原生窗口尺寸。
    /// 该修补不是用户选项，只在 render scale 小于 1 时安装。
    [GameMember(GameUse.Uses, "System.Void KPlayerPrefs::Save()")]
    [GameMember(GameUse.Uses, "System.Void GraphicsOptionsScreen::SetResolutionFromPrefs()")]
    public static class WindowResolutionPrefs
    {
        public const string Name = "native-window-resolution-prefs";
        public static float Scale = 1f;
        public static Func<int> NativeWidth = () => Screen.width;
        public static Func<int> NativeHeight = () => Screen.height;

        public static void Install(Harmony harmony)
        {
            if (Scale == 1f) return;
            var save = AccessTools.Method(typeof(KPlayerPrefs), nameof(KPlayerPrefs.Save))
                       ?? throw new MissingMethodException("KPlayerPrefs", "Save");
            var read = AccessTools.Method(typeof(GraphicsOptionsScreen), "SetResolutionFromPrefs")
                       ?? throw new MissingMethodException("GraphicsOptionsScreen", "SetResolutionFromPrefs");
            harmony.Patch(save, prefix: new HarmonyMethod(typeof(WindowResolutionPrefs), nameof(BeforeSave)));
            harmony.Patch(read, prefix: new HarmonyMethod(typeof(WindowResolutionPrefs), nameof(BeforeRead)));
        }

        static void BeforeSave() => UseNativeWindowSize();
        static void BeforeRead() => UseNativeWindowSize();

        static void UseNativeWindowSize()
        {
            var ints = KPlayerPrefs.instance.ints;
            bool windowed = ints.TryGetValue("FullScreen", out int fullScreen) ? fullScreen == 0 : Screen.fullScreenMode == FullScreenMode.Windowed;
            if (!windowed) return;
            int width = NativeWidth(), height = NativeHeight();
            if (width <= 0 || height <= 0) return;
            ints["ResolutionWidth"] = width;
            ints["ResolutionHeight"] = height;
        }
    }
}
