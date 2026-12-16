using Makaretu.Dns;

namespace DeckPulse.Companion.Services;

public sealed class MdnsAdvertiserService : IDisposable
{
    private ServiceDiscovery? _serviceDiscovery;
    private ServiceProfile? _profile;

    public void Start(int port)
    {
        try
        {
            var instanceName = $"DeckPulse-{Environment.MachineName}";
            _profile = new ServiceProfile(instanceName, "_deckpulse._tcp", (ushort)port);
            _profile.AddProperty("name", Environment.MachineName);
            _profile.AddProperty("ver", "1");

            _serviceDiscovery = new ServiceDiscovery();
            _serviceDiscovery.Advertise(_profile);
        }
        catch
        {
            // mDNS is best-effort; QR/manual IP pairing always remains available.
        }
    }

    public void Dispose()
    {
        try
        {
            if (_profile != null && _serviceDiscovery != null)
                _serviceDiscovery.Unadvertise(_profile);
        }
        catch { }

        try
        {
            _serviceDiscovery?.Dispose();
        }
        catch { }
    }
}
