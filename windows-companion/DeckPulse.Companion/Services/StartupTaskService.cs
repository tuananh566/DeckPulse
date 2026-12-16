using System.Diagnostics;
using System.IO;
using System.Security;
using System.Text;

namespace DeckPulse.Companion.Services;

public static class StartupTaskService
{
    private const string TaskName = "DeckPulseCompanion";

    public static bool IsEnabled()
    {
        try
        {
            using var proc = Process.Start(new ProcessStartInfo("schtasks.exe", $"/Query /TN \"{TaskName}\"")
            {
                CreateNoWindow = true,
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            });
            proc?.WaitForExit(3000);
            return proc?.ExitCode == 0;
        }
        catch
        {
            return false;
        }
    }

    public static bool SetEnabled(bool enable, out string? error)
    {
        error = null;
        try
        {
            if (!enable)
            {
                using var del = Process.Start(new ProcessStartInfo("schtasks.exe", $"/Delete /TN \"{TaskName}\" /F")
                {
                    CreateNoWindow = true,
                    UseShellExecute = false,
                    RedirectStandardError = true
                });
                del?.WaitForExit(4000);
                return del == null || del.ExitCode == 0 || !IsEnabled();
            }

            var exePath = Environment.ProcessPath;
            if (string.IsNullOrWhiteSpace(exePath) || !File.Exists(exePath))
            {
                error = "Không xác định được đường dẫn file thực thi hiện tại.";
                return false;
            }

            var workDir = Path.GetDirectoryName(exePath) ?? "";
            var escapedExe = SecurityElement.Escape(exePath);
            var escapedWorkDir = SecurityElement.Escape(workDir);

            var xml = $@"<?xml version=""1.0"" encoding=""UTF-16""?>
<Task version=""1.2"" xmlns=""http://schemas.microsoft.com/windows/2004/02/mit/task"">
  <Triggers>
    <LogonTrigger>
      <Enabled>true</Enabled>
    </LogonTrigger>
  </Triggers>
  <Principals>
    <Principal id=""Author"">
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context=""Author"">
    <Exec>
      <Command>{escapedExe}</Command>
      <Arguments>--autostart</Arguments>
      <WorkingDirectory>{escapedWorkDir}</WorkingDirectory>
    </Exec>
  </Actions>
</Task>";

            var tempXml = Path.Combine(Path.GetTempPath(), $"deckpulse_task_{Guid.NewGuid():N}.xml");
            try
            {
                File.WriteAllText(tempXml, xml, Encoding.Unicode);
                using var create = Process.Start(new ProcessStartInfo("schtasks.exe", $"/Create /TN \"{TaskName}\" /XML \"{tempXml}\" /F")
                {
                    CreateNoWindow = true,
                    UseShellExecute = false,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                });
                if (create == null)
                {
                    error = "Không thể chạy schtasks.exe.";
                    return false;
                }
                var stderr = create.StandardError.ReadToEnd();
                create.WaitForExit(5000);
                if (create.ExitCode != 0)
                {
                    error = string.IsNullOrWhiteSpace(stderr) ? $"Mã lỗi {create.ExitCode}" : stderr.Trim();
                    return false;
                }
                return true;
            }
            finally
            {
                try { if (File.Exists(tempXml)) File.Delete(tempXml); } catch { }
            }
        }
        catch (Exception ex)
        {
            error = ex.Message;
            return false;
        }
    }
}
