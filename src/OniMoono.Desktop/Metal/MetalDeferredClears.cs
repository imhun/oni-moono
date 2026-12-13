using System;
using System.Collections.Generic;
using UnityEngine;

namespace OniMoono.Desktop.Metal
{
    /// 渲染纹理在下一次绘制前仍欠着的 clear。目标仍是当前目标时收到的 clear，在稍后开始 pass
    /// 时含义不变：由本类管理的 pass 会用 load action 写入原本由 clear 写入的像素。把 clear
    /// 留到目标下一次实际绘制（MetalPassMerge），可以省掉只做 clear 的空 pass。游戏的一帧中，
    /// 这是 TempBuffer 1 在 MRT 复制前和 overlay 前的 clear，约两个 pass 及其附件存储。仅限
    /// 设备线程。
    internal sealed class MetalDeferredClears
    {
        internal readonly record struct Key(int Count, int Level, nint Color0, nint Color1, nint Color2, nint Color3,
            nint Color4, nint Color5, nint Color6, nint Color7, nint Depth);

        /// clear 到来时的目标快照，供提前采样或回读时立即物化。
        internal sealed record Attachments(int Count, nint[] Colors, nint[] Resolves, int[] Levels, nint[] Formats,
            nint Depth, bool Stencil, int Samples, int Width, int Height, string Name);

        internal readonly record struct Clear(bool Color, Color ColorValue, bool Depth, float DepthValue, Attachments Attachments);

        readonly Dictionary<Key, Clear> pending = new();
        readonly List<Key> order = new();

        /// 屏幕目标和多重采样目标仍立即 clear：屏幕本帧就要呈现，延迟的多重采样 resolve 也没有
        /// 后续 pass 可承载。
        public static bool CanDefer(MetalDevice.BoundTarget target)
            => target?.Colors != null && target.Name != null;

        public static Key For(MetalDevice.BoundTarget target, int count, ReadOnlySpan<nint> colors, nint depth)
        {
            return new Key(count, target?.Level ?? 0, At(colors, count, 0), At(colors, count, 1), At(colors, count, 2), At(colors, count, 3),
                At(colors, count, 4), At(colors, count, 5), At(colors, count, 6), At(colors, count, 7), depth);
        }

        static nint At(ReadOnlySpan<nint> colors, int count, int i) => i < count && i < colors.Length ? colors[i] : 0;

        public void Keep(Key key, bool color, Color colorValue, bool depth, float depthValue, Attachments attachments = null)
        {
            if (!color && !depth) return;
            pending.TryGetValue(key, out var had);
            pending[key] = new Clear(
                color || had.Color,
                color ? colorValue : had.ColorValue,
                depth || had.Depth,
                depth ? depthValue : had.DepthValue,
                attachments ?? had.Attachments);
            order.Remove(key);
            order.Add(key);
        }

        public bool Take(Key key, out Clear clear)
        {
            if (!pending.Remove(key, out clear)) return false;
            order.Remove(key);
            return true;
        }

        /// 目标在再次绘制前被采样或回读，不能再等待。
        public bool TakeRead(nint texture, out Clear clear)
        {
            foreach (var key in order)
            {
                if (!Contains(key, texture)) continue;
                clear = pending[key];
                Drop(key);
                return true;
            }
            clear = default;
            return false;
        }

        /// 当前 pass 使用了另一个目标待清理的附件：按 clear 到达顺序取出一条，调用方先把
        /// 它物化，再打开当前 pass。
        public bool TakeAnyUsing(ReadOnlySpan<nint> textures, out Clear clear)
        {
            foreach (var key in order)
                foreach (var texture in textures)
                    if (Contains(key, texture))
                    {
                        clear = pending[key];
                        Drop(key);
                        return true;
                    }
            clear = default;
            return false;
        }

        /// 另一目标的待处理 clear 与当前 pass 共用附件。此时不能只消费当前目标的 clear，
        /// 否则可能把较晚的共享 clear 排到较早的 clear 前面。
        public bool HasOtherUsing(in Key exact, ReadOnlySpan<nint> textures)
        {
            foreach (var key in order)
            {
                if (key.Equals(exact)) continue;
                foreach (var texture in textures)
                    if (Contains(key, texture)) return true;
            }
            return false;
        }

        public bool Contains(nint texture)
        {
            foreach (var key in pending.Keys)
                if (Contains(key, texture))
                    return true;
            return false;
        }

        public void Forget(ReadOnlySpan<nint> textures)
        {
            var keys = new List<Key>();
            foreach (var key in pending.Keys)
                foreach (var texture in textures)
                    if (texture != 0 && Contains(key, texture))
                    {
                        keys.Add(key);
                        break;
                    }
            foreach (var key in keys) Drop(key);
        }

        public void ClearAll()
        {
            pending.Clear();
            order.Clear();
        }

        void Drop(in Key key)
        {
            pending.Remove(key);
            order.Remove(key);
        }

        static bool Contains(in Key key, nint texture)
            => texture != 0 && (key.Color0 == texture || key.Color1 == texture || key.Color2 == texture || key.Color3 == texture
                || key.Color4 == texture || key.Color5 == texture || key.Color6 == texture || key.Color7 == texture || key.Depth == texture);
    }
}
