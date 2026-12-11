using System.Linq;
using OniMoono.Host;
using OniMoono.Host.GameTweaks;
using Xunit;

namespace OniMoono.Tests
{
    public class RenderScaleTests
    {
        [Fact]
        public void TheCommandLineAcceptsAScaleBetweenOneQuarterAndNative()
        {
            Assert.Equal(0.75f, Options.Parse(["--render-scale", "0.75"])!.RenderScale);
            Assert.Equal(0.5f, Options.Parse(["--render-scale", "0.5"])!.RenderScale);
            Assert.Equal(1f, Options.Parse(["--render-scale", "1.0"])!.RenderScale);
        }

        [Fact]
        public void InvalidScalesAreRejected()
        {
            Assert.Null(Options.Parse(["--render-scale", "0.2"]));
            Assert.Null(Options.Parse(["--render-scale", "1.1"]));
            Assert.Null(Options.Parse(["--render-scale", "abc"]));
        }

        [Fact]
        public void TheSettingsFileKeepsTheRenderScale()
        {
            var file = PlayerSettings.Parse("""{ "renderScale": 0.5 }""");
            Assert.Equal("{\"renderScale\":0.5}", file.ToJson(indented: false));
        }

        [Fact]
        public void TheSettingsFileRejectsScalesOutsideTheCommandLinesRange()
        {
            Assert.Throws<System.FormatException>(() => PlayerSettings.Parse("""{ "renderScale": 0.2 }"""));
            Assert.Throws<System.FormatException>(() => PlayerSettings.Parse("""{ "renderScale": 1.1 }"""));
        }

        [Fact]
        public void TheSettingsFileSuppliesTheScaleWhenTheCommandLineDoesNot()
        {
            var file = PlayerSettings.Parse("""{ "renderScale": 0.5 }""");
            var effective = EffectiveOptions.Resolve([], [], [], null, false, file);
            Assert.Equal("render scale 0.5 (the settings file)",
                effective.Describe().Single(line => line.StartsWith("render scale ", System.StringComparison.Ordinal)));
        }

        [Fact]
        public void TheCommandLineWinsOverTheSettingsFile()
        {
            var file = PlayerSettings.Parse("""{ "renderScale": 0.5 }""");
            var effective = EffectiveOptions.Resolve([], [], [], null, false, file, commandLineRenderScale: 1f);
            Assert.Equal((1f, OptionSource.CommandLine), (effective.RenderScale, effective.RenderScaleSource));
            Assert.Equal("render scale 1 (the command line)",
                effective.Describe().Single(line => line.StartsWith("render scale ", System.StringComparison.Ordinal)));
        }

        [Fact]
        public void OnlyIntelMacsDefaultToBalanced()
        {
            Assert.Equal(0.75f, EffectiveOptions.DefaultRenderScaleFor(intelMac: true));
            Assert.Equal(1f, EffectiveOptions.DefaultRenderScaleFor(intelMac: false));
        }

        [Fact]
        public void TheTweaksScreenOffersNativeBalancedAndPerformance()
        {
            var row = System.Linq.Enumerable.First(GameTweakNames.Rows, r => r.Id == "render-scale");
            Assert.Same(GameTweakNames.OptionsGraphics, row.Group);
            Assert.False(row.IsTweak);
            Assert.Equal(["1", "0.75", "0.5"], row.Choices);
            Assert.Equal("--render-scale 0.25..1.0", row.LaunchOption);
        }

        [Fact]
        public void ACommandLineScaleLocksTheTweaksRow()
        {
            var row = System.Linq.Enumerable.First(GameTweakNames.Rows, r => r.Id == "render-scale");
            var effective = EffectiveOptions.Resolve([], [], [], null, false, new PlayerSettings(), commandLineRenderScale: 0.5f);
            var state = TweakRowState.Of(row, effective, new PlayerSettings());
            Assert.Equal((2, true, System.Array.IndexOf(row.Choices!, EffectiveOptions.DefaultRenderScale.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture))),
                state);
        }

        [Fact]
        public void TheTweaksScreenSavesTheChosenScale()
        {
            var row = System.Linq.Enumerable.First(GameTweakNames.Rows, r => r.Id == "render-scale");
            var saved = SettingsEdit.Apply(new PlayerSettings(), [row], [row.Id], [2], EffectiveOptions.DefaultSandbox);
            Assert.Equal("{\"renderScale\":0.5}", saved.ToJson(indented: false));
        }

        [Fact]
        public void TheTweaksScreenLeavesTheDefaultOutOfTheFile()
        {
            var row = System.Linq.Enumerable.First(GameTweakNames.Rows, r => r.Id == "render-scale");
            var byDefault = System.Array.IndexOf(row.Choices!,
                EffectiveOptions.DefaultRenderScale.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture));
            var saved = SettingsEdit.Apply(new PlayerSettings(), [row], [row.Id], [byDefault], EffectiveOptions.DefaultSandbox);
            Assert.Equal("{}", saved.ToJson(indented: false));
        }
    }
}
