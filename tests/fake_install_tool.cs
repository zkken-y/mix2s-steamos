// Offline Fastboot/ADB simulator. Never opens USB or invokes the real tools.
using System;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
class FakeInstallTool {
    static string Root = Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, ".."));
    static string Mode { get { return File.ReadAllText(Path.Combine(Root, "mode.txt")).Trim(); } }
    static string HashBackup() {
        using (var hash = SHA256.Create()) {
            var block = new byte[1024 * 1024];
            Encoding.ASCII.GetBytes("ANDROID!").CopyTo(block, 0);
            for (int i = 0; i < 64; i++) {
                hash.TransformBlock(block, 0, block.Length, null, 0);
                if (i == 0) Array.Clear(block, 0, 8);
            }
            hash.TransformFinalBlock(new byte[0], 0, 0);
            return BitConverter.ToString(hash.Hash).Replace("-", "").ToLowerInvariant();
        }
    }
    static int Main(string[] args) {
        bool adb = Path.GetFileNameWithoutExtension(Environment.GetCommandLineArgs()[0]) == "adb";
        string[] a = args;
        if (a.Length >= 2 && a[0] == "-s") a = a.Skip(2).ToArray();
        if (a.Length >= 2 && a[0] == "-S") a = a.Skip(2).ToArray();
        if (a.Length == 0) return 1;
        if (a[0] == "devices") {
            bool recovery = (Mode == "recovery" || Mode == "swap") && !File.Exists(Path.Combine(Root, "fastboot-ready"));
            if (adb) {
                Console.WriteLine("List of devices attached");
                if (recovery) Console.WriteLine("MOCK123\trecovery");
            } else if (!recovery) {
                Console.WriteLine((Mode == "swap" ? "OTHER" : "MOCK123") + "\tfastboot");
                if (Mode == "multiple") Console.WriteLine("MOCK456\tfastboot");
            }
            return 0;
        }
        if (!adb && a[0] == "getvar") {
            string value;
            switch (a[1]) {
                case "product": value = Mode == "wrong" ? "sagit" : "polaris"; break;
                case "unlocked": value = Mode == "locked" ? "no" : "yes"; break;
                case "partition-size:boot": value = "0x4000000"; break;
                case "partition-size:userdata": value = Mode == "small" ? "0x100000000" : "0xc00000000"; break;
                default: return 1;
            }
            Console.Error.WriteLine(a[1] + ": " + value);
            return 0;
        }
        if (adb && a[0] == "shell") {
            string command = String.Join(" ", a.Skip(1));
            if (command.Contains("ro.product.device")) Console.WriteLine("polaris");
            else if (command == "id -u") Console.WriteLine("0");
            else if (command.Contains("ro.twrp.version")) Console.WriteLine("3.7.0");
            else if (command.Contains("blockdev")) Console.WriteLine(command.Contains("userdata") ? "51539607552" : "67108864");
            else if (command.Contains("sha256sum")) Console.WriteLine(HashBackup() + "  /dev/block/mock");
            else return 1;
            return 0;
        }
        if (adb && a[0] == "exec-out") {
            var stream = Console.OpenStandardOutput();
            var block = new byte[1024 * 1024];
            Encoding.ASCII.GetBytes("ANDROID!").CopyTo(block, 0);
            for (int i = 0; i < 64; i++) { stream.Write(block, 0, block.Length); if (i == 0) Array.Clear(block, 0, 8); }
            return 0;
        }
        if (adb && a[0] == "reboot") { File.WriteAllText(Path.Combine(Root, "fastboot-ready"), "1"); return 0; }
        if (!adb && a[0] == "flash") {
            File.AppendAllText(Path.Combine(Root, "writes.txt"), a[1] + "\n");
            if (Mode == "fail-" + a[1]) { Console.Error.WriteLine("FAILED (simulated)"); return 1; }
            Console.Error.WriteLine("Writing '" + a[1] + "' OKAY [0.1s]");
            return 0;
        }
        if (!adb && a[0] == "reboot") { File.AppendAllText(Path.Combine(Root, "writes.txt"), "reboot\n"); return 0; }
        return 1;
    }
}
