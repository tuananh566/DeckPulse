using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace DeckPulse.Companion.Services;

public static class NetworkHelper
{
    public static List<string> GetLocalIPv4Addresses()
    {
        var preferred = new List<string>();
        var secondary = new List<string>();

        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up)
                    continue;
                if (nic.NetworkInterfaceType == NetworkInterfaceType.Loopback ||
                    nic.NetworkInterfaceType == NetworkInterfaceType.Tunnel)
                    continue;

                var desc = $"{nic.Name} {nic.Description}".ToLowerInvariant();
                bool isVirtual = desc.Contains("virtual") ||
                                 desc.Contains("vmware") ||
                                 desc.Contains("virtualbox") ||
                                 desc.Contains("hyper-v") ||
                                 desc.Contains("vethernet") ||
                                 desc.Contains("wsl");

                bool isPreferred = nic.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ||
                                   nic.NetworkInterfaceType == NetworkInterfaceType.Ethernet ||
                                   desc.Contains("apple") ||
                                   desc.Contains("rndis") ||
                                   desc.Contains("wi-fi");

                foreach (var uni in nic.GetIPProperties().UnicastAddresses)
                {
                    if (uni.Address.AddressFamily != AddressFamily.InterNetwork)
                        continue;

                    var ip = uni.Address.ToString();
                    if (ip.StartsWith("169.254.") || ip == "127.0.0.1")
                        continue;

                    if (isVirtual)
                        secondary.Add(ip);
                    else if (isPreferred)
                        preferred.Add(ip);
                    else
                        secondary.Add(ip);
                }
            }
        }
        catch { }

        return preferred
            .Concat(secondary)
            .Distinct()
            .ToList();
    }

    public static string BuildPairingUri(int port, string token)
    {
        var hosts = GetLocalIPv4Addresses();
        var hostsParam = Uri.EscapeDataString(string.Join(",", hosts));
        var nameParam = Uri.EscapeDataString(Environment.MachineName);
        var tokenParam = Uri.EscapeDataString(token);
        return $"deckpulse://pair?hosts={hostsParam}&port={port}&token={tokenParam}&name={nameParam}";
    }
}
