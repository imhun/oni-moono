using System.Linq;
using OniMoono.Host;
using OniMoono.Host.GameTweaks;
using Xunit;

namespace OniMoono.Tests
{
    public class RenderScaleRemovalTests
    {
        [Fact]
        public void TheCommandLineRejectsTheRemovedRenderScaleOption()
        {
            Assert.Null(Options.Parse(["--render-scale", "0.75"]));
            Assert.Null(Options.Parse(["--render-scale", "1"]));
        }

        [Fact]
        public void TheSettingsFileIgnoresTheRemovedRenderScale()
        {
            var file = PlayerSettings.Parse("""{ "renderScale": 0.5 }""");
            Assert.Equal("{}", file.ToJson(indented: false));
        }

        [Fact]
        public void TheTweaksScreenDoesNotOfferRenderScale()
        {
            Assert.Equal(0, GameTweakNames.Rows.Count(r => r.Id == "render-scale"));
        }
    }
}
