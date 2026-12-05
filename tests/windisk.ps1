# SP-DOS - windisk.ps1
# A pretend Windows drive for the tests of INSTALL: a disk image with the
# partitions Windows makes, random bytes in them, and free space. And the
# check afterwards, which reads the partition tables by itself, with none of
# SP-DOS's own code.
#
#   New-SpWinDisk file MB          make one, and a copy of it: file.orig
#   Test-SpWinDisk file N          after INSTALL: both partition tables are
#                                  right and the same, N partitions are new,
#                                  and nothing outside them has changed.
#                                  With N = 0 the tables are the old ones.
#                                  Returns '' or what's wrong.

if (-not ('SpWinDisk' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public static class SpWinDisk
{
    static uint Crc(byte[] d, int at, int n)
    {
        uint c = 0xFFFFFFFF;
        for (int i = 0; i < n; i++)
        {
            c ^= d[at + i];
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;
        }
        return ~c;
    }
    static void Put(byte[] d, int at, long v, int n) { for (int i = 0; i < n; i++) d[at + i] = (byte)(v >> (8 * i)); }
    static void Entry(byte[] e, int i, string type, byte id, long start, long n, string name)
    {
        new Guid(type).ToByteArray().CopyTo(e, i * 128);
        for (int k = 0; k < 16; k++) e[i * 128 + 16 + k] = (byte)(id * 17 + k);
        Put(e, i * 128 + 32, start, 8);
        Put(e, i * 128 + 40, start + n - 1, 8);
        Encoding.Unicode.GetBytes(name).CopyTo(e, i * 128 + 56);
    }
    static byte[] Header(long me, long other, long entries, long blocks, uint crc)
    {
        byte[] h = new byte[512];
        Encoding.ASCII.GetBytes("EFI PART").CopyTo(h, 0);
        Put(h, 8, 0x10000, 4); Put(h, 12, 92, 4);
        Put(h, 24, me, 8); Put(h, 32, other, 8);
        Put(h, 40, 34, 8); Put(h, 48, blocks - 34, 8);
        for (int k = 0; k < 16; k++) h[56 + k] = (byte)(0xA0 + k);
        Put(h, 72, entries, 8); Put(h, 80, 128, 4); Put(h, 84, 128, 4);
        Put(h, 88, crc, 4);
        Put(h, 16, Crc(h, 0, 92), 4);
        return h;
    }
    static void Write(FileStream f, long block, byte[] d) { f.Position = block * 512; f.Write(d, 0, d.Length); }

    public static void Make(string file, int mb)
    {
        const long M = 2048;
        long blocks = mb * M;
        byte[] e = new byte[16384];
        Entry(e, 0, "C12A7328-F81F-11D2-BA4B-00A0C93EC93B", 1, M, 100 * M, "EFI system partition");
        Entry(e, 1, "E3C9E316-0B5C-4DB8-817D-F92DF00215AE", 2, 101 * M, 16 * M, "Microsoft reserved partition");
        Entry(e, 2, "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7", 3, 117 * M, 200 * M, "Basic data partition");
        Entry(e, 3, "DE94BBA4-06D1-4D40-A16A-BFD50179D6AC", 4, blocks - 101 * M, 100 * M, "");
        uint crc = Crc(e, 0, e.Length);
        byte[] mbr = new byte[512];
        mbr[448] = 2; mbr[450] = 0xEE; mbr[451] = mbr[452] = mbr[453] = 0xFF;
        Put(mbr, 454, 1, 4); Put(mbr, 458, blocks - 1, 4);
        mbr[510] = 0x55; mbr[511] = 0xAA;
        Random r = new Random(5);
        byte[] junk = new byte[65536];
        using (FileStream f = new FileStream(file, FileMode.Create))
        {
            f.SetLength(blocks * 512);
            Write(f, 0, mbr);
            Write(f, 1, Header(1, blocks - 1, 2, blocks, crc));
            Write(f, 2, e);
            for (int i = 0; i < 4; i++)
            {
                long s = BitConverter.ToInt64(e, i * 128 + 32), l = BitConverter.ToInt64(e, i * 128 + 40);
                foreach (long b in new long[] { s, (s + l) / 2, l - 127 }) { r.NextBytes(junk); Write(f, b, junk); }
            }
            Write(f, blocks - 33, e);
            Write(f, blocks - 1, Header(blocks - 1, 1, blocks - 33, blocks, crc));
        }
        File.Copy(file, file + ".orig", true);
    }

    static string Table(FileStream f, long at, long other, out byte[] e)
    {
        byte[] h = new byte[512];
        e = new byte[16384];
        f.Position = at * 512; f.Read(h, 0, 512);
        if (Encoding.ASCII.GetString(h, 0, 8) != "EFI PART") return "no partition table in block " + at;
        uint crc = BitConverter.ToUInt32(h, 16);
        Put(h, 16, 0, 4);
        if (Crc(h, 0, 92) != crc) return "wrong checksum in block " + at;
        if (BitConverter.ToInt64(h, 24) != at || BitConverter.ToInt64(h, 32) != other) return "wrong block numbers in block " + at;
        f.Position = BitConverter.ToInt64(h, 72) * 512; f.Read(e, 0, e.Length);
        if (Crc(e, 0, e.Length) != BitConverter.ToUInt32(h, 88)) return "wrong checksum of the entries for block " + at;
        return "";
    }

    public static string Check(string file, int count)
    {
        using (FileStream f = new FileStream(file, FileMode.Open, FileAccess.Read))
        using (FileStream o = new FileStream(file + ".orig", FileMode.Open, FileAccess.Read))
        {
            long blocks = o.Length / 512;
            byte[] e, e2, old;
            string s = Table(f, 1, blocks - 1, out e);
            if (s != "") return s;
            s = Table(f, blocks - 1, 1, out e2);
            if (s != "") return s;
            s = Table(o, 1, blocks - 1, out old);
            if (s != "") return s;
            List<long[]> made = new List<long[]>(), all = new List<long[]>();
            for (int i = 0; i < 128; i++)
            {
                bool was = false, same = true;
                for (int k = 0; k < 128; k++)
                {
                    if (e[i * 128 + k] != e2[i * 128 + k]) return "the two tables aren't the same";
                    if (old[i * 128 + k] != 0) was = true;
                    if (old[i * 128 + k] != e[i * 128 + k]) same = false;
                }
                if (was && !same) return "partition " + (i + 1) + " was changed";
                long[] p = { BitConverter.ToInt64(e, i * 128 + 32), BitConverter.ToInt64(e, i * 128 + 40) };
                if (p[0] == 0) continue;
                if (p[0] < 34 || p[1] < p[0] || p[1] > blocks - 34) return "partition " + (i + 1) + " is out of bounds";
                foreach (long[] q in all) if (p[0] <= q[1] && q[0] <= p[1]) return "partition " + (i + 1) + " overlaps another";
                all.Add(p);
                if (!was) made.Add(p);
            }
            if (made.Count != count) return made.Count + " new partitions, not " + count;
            if (count == 0) return "";      // the free space was used: only the table counts
            byte[] a = new byte[1 << 20], b = new byte[1 << 20];
            for (long at = 0; at < blocks; at += 2048)
            {
                f.Position = o.Position = at * 512;
                int n = f.Read(a, 0, a.Length);
                o.Read(b, 0, n);
                if (System.Linq.Enumerable.SequenceEqual(a, b)) continue;
                for (int i = 0; i < n; i++)
                {
                    long k = at + i / 512;
                    if (a[i] == b[i] || (k >= 1 && k < 34) || k >= blocks - 33) continue;
                    if (!made.Exists(delegate(long[] p) { return k >= p[0] && k <= p[1]; })) return "block " + k + " was changed";
                }
            }
            return "";
        }
    }
}
'@ -ReferencedAssemblies System.Core
}

function New-SpWinDisk([string]$File, [int]$SizeMB) { [SpWinDisk]::Make($File, $SizeMB) }
function Test-SpWinDisk([string]$File, [int]$Count) { return [SpWinDisk]::Check($File, $Count) }
