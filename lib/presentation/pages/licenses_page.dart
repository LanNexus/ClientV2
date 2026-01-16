import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

class LicensesPage extends StatefulWidget {
  const LicensesPage({super.key});

  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  final Future<LicenseData> licenses = LicenseRegistry.licenses
      .fold<LicenseData>(LicenseData(), (prev, license) => prev..addLicense(license))
      .then((licenseData) => licenseData..sortPackages());

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: Column(
        children: [
          // Custom header without back button
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
            ),
            child: Row(
              children: [
                Icon(Icons.description_outlined, size: 28, color: colorScheme.primary),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Open Source Licenses', style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        'Third-party packages used in this application',
                        style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Licenses list
          Expanded(
            child: FutureBuilder<LicenseData>(
              future: licenses,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error_outline, size: 48, color: colorScheme.error),
                        const SizedBox(height: 16),
                        Text('Error loading licenses', style: textTheme.titleMedium),
                      ],
                    ),
                  );
                }

                final licenseData = snapshot.data!;
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: licenseData.packages.length,
                  itemBuilder: (context, index) {
                    final package = licenseData.packages[index];
                    return _LicenseCard(package: package, licenseEntries: licenseData.packageLicenseBindings[package]!);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LicenseCard extends StatelessWidget {
  final String package;
  final List<LicenseEntry> licenseEntries;

  const _LicenseCard({required this.package, required this.licenseEntries});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        childrenPadding: const EdgeInsets.all(16),
        leading: Icon(Icons.inventory_2_outlined, color: colorScheme.primary),
        title: Text(package, style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text(
          '${licenseEntries.length} ${licenseEntries.length == 1 ? 'license' : 'licenses'}',
          style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: licenseEntries.map((entry) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ...entry.paragraphs.map((paragraph) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            paragraph.text,
                            style: textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.5),
                          ),
                        );
                      }),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class LicenseData {
  final List<String> packages = <String>[];
  final Map<String, List<LicenseEntry>> packageLicenseBindings = <String, List<LicenseEntry>>{};

  void addLicense(LicenseEntry entry) {
    for (final String package in entry.packages) {
      if (!packages.contains(package)) {
        packages.add(package);
      }
      packageLicenseBindings.putIfAbsent(package, () => <LicenseEntry>[]).add(entry);
    }
  }

  void sortPackages() {
    packages.sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }
}
