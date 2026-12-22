import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../connections/data/models/connection_models.dart';
import '../../../connections/presentation/screens/private_chat_page.dart';
import '../../../contacts/presentation/providers/contacts_provider.dart';
import '../../../contacts/presentation/screens/add_contact_page.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../easyadserver/presentation/widgets/easyadserver_sync_helper.dart';
import '../../../events/data/models/event_models.dart';
import '../../../events/presentation/providers/events_provider.dart';
import '../../../events/presentation/screens/event_detail_page.dart';
import '../../../leadfinder/data/models/leadfinder_models.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../../../media/data/models/company_media_models.dart';
import '../../../media/presentation/widgets/company_media_widgets.dart';
import '../../../qr/presentation/screens/qr_scanner_page.dart';
import '../../../qr/presentation/widgets/lead_qr_sheet.dart';
import '../../../scan_card/data/models/scan_card_models.dart';
import '../../data/models/map_models.dart';
import '../providers/map_provider.dart';
import '../widgets/ask_my_network_section.dart';

class MapPage extends StatefulWidget {
  const MapPage({
    super.key,
    this.initialAreaFilter,
    this.tileProvider,
    this.isActive = true,
  });

  final String? initialAreaFilter;
  final TileProvider? tileProvider;
  final bool isActive;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _askNetworkController = TextEditingController();
  String? _lastAppliedInitialFilter;
  LatLng? _lastAutoCenteredUserPos;
  bool _hasAutoFittedPins = false;

  bool _lastAppliedActive = false;
  bool _mapReady = false;
  bool _isAskNetworkExpanded = true;
  double _currentZoom = 11.8;

  @override
  void initState() {
    super.initState();
    _lastAppliedInitialFilter = widget.initialAreaFilter;
    _lastAppliedActive = widget.isActive;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final provider = context.read<MapProvider>();
      await provider.initialize(
        initialAreaFilter: widget.initialAreaFilter,
      );
      try {
        if (mounted) {
          context.read<EventsProvider>().loadEvents(silent: true);
        }
      } on ProviderNotFoundException {
        // Optional in isolated widget tests
      }
      if (mounted) {
        final lfProvider = readLeadFinderProviderSafely(context);
        if (lfProvider != null) {
          ContactsProvider? contactsProvider;
          try {
            contactsProvider = context.read<ContactsProvider>();
          } on ProviderNotFoundException {
            // Optional in isolated widget tests
          }
          lfProvider.registerProgressRefresh(() {
            if (!mounted) return;
            provider.loadMapContacts(force: true);
            contactsProvider?.loadContacts(force: true);
          });
          lfProvider.loadStatus();
        }
        readEasyAdServerProviderSafely(context)?.loadStatus();
      }
      if (mounted && widget.isActive) {
        _syncCameraAfterLoad(provider);
      }
    });
  }

  @override
  void didUpdateWidget(covariant MapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialAreaFilter != _lastAppliedInitialFilter) {
      _lastAppliedInitialFilter = widget.initialAreaFilter;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context
            .read<MapProvider>()
            .setAreaFilterExplicit(widget.initialAreaFilter);
      });
    }
    if (widget.isActive && !_lastAppliedActive) {
      _lastAppliedActive = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final provider = context.read<MapProvider>();
        await provider.loadMapContacts(force: true);
        try {
          if (mounted) {
            context.read<EventsProvider>().loadEvents(silent: true);
          }
        } on ProviderNotFoundException {
          // Optional in isolated widget tests
        }
        if (mounted && widget.isActive) {
          _fitPinsAndUser(provider);
        }
      });
    } else if (!widget.isActive) {
      _lastAppliedActive = false;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _askNetworkController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _syncCameraAfterLoad(MapProvider provider) {
    if (!widget.isActive || !_mapReady || provider.viewMode != MapViewMode.map) {
      return;
    }
    final userPos = provider.userPosition;
    final pins = provider.mapPinContacts;

    if (userPos != null && _lastAutoCenteredUserPos != userPos) {
      _lastAutoCenteredUserPos = userPos;
      if (pins.isNotEmpty && !provider.filterWithinRadius) {
        _fitPinsAndUser(provider);
      } else {
        try {
          _mapController.move(userPos, 11.8);
        } catch (_) {}
      }
      return;
    }

    if (!_hasAutoFittedPins && pins.isNotEmpty) {
      _hasAutoFittedPins = true;
      _fitPinsAndUser(provider);
    }
  }

  void _fitPinsAndUser(MapProvider provider) {
    if (!widget.isActive || !_mapReady) return;
    final points = <LatLng>[
      if (provider.userPosition != null) provider.userPosition!,
      ...provider.mapPinContacts.map((c) => c.latLng!),
    ];
    if (points.isEmpty) return;
    try {
      if (points.length == 1) {
        _mapController.move(points.first, 12.2);
      } else {
        _mapController.fitCamera(
          CameraFit.coordinates(
            coordinates: points,
            padding: const EdgeInsets.all(56),
            maxZoom: 14.5,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _handleSessionExpired() async {
    final auth = context.read<AuthProvider>();
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  Future<void> _callContact(MapContact contact) async {
    final phone = contact.primaryPhone.replaceAll(RegExp(r'\s+'), '');
    if (phone.isEmpty) {
      _showSnackBar('No phone number saved for this contact.', isError: true);
      return;
    }
    final uri = Uri(scheme: 'tel', path: phone);
    final launched = await launchUrl(uri);
    if (!launched) {
      _showSnackBar('Unable to open phone dialer.', isError: true);
    }
  }

  Future<void> _openDirections(MapContact contact) async {
    Uri uri;
    if (contact.hasCoordinates) {
      uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${contact.latitude},${contact.longitude}',
      );
    } else if (contact.mapUrl.isNotEmpty) {
      uri = Uri.parse(contact.mapUrl);
    } else if (contact.address.isNotEmpty) {
      final q = Uri.encodeComponent(contact.address);
      uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$q');
    } else {
      _showSnackBar('No address or coordinates available.', isError: true);
      return;
    }

    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      _showSnackBar('Could not launch directions.', isError: true);
    }
  }

  Future<void> _openInGoogleMaps(MapContact contact) async {
    Uri? uri;
    if (contact.mapUrl.isNotEmpty) {
      uri = Uri.tryParse(contact.mapUrl);
    }
    if (uri == null) {
      if (contact.hasCoordinates) {
        uri = Uri.parse(
          'https://www.google.com/maps/search/?api=1&query=${contact.latitude},${contact.longitude}',
        );
      } else {
        final queryText = [
          contact.company,
          contact.address,
          contact.area,
        ].where((s) => s.trim().isNotEmpty).join(', ');
        if (queryText.isEmpty) {
          _showSnackBar('No Google Maps link or location available.', isError: true);
          return;
        }
        uri = Uri.parse(
          'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(queryText)}',
        );
      }
    }

    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      _showSnackBar('Could not open Google Maps.', isError: true);
    }
  }

  void _openProfileAndMedia(MapContact contact) {
    final provider = context.read<MapProvider>();
    showCompanyProfileMediaSheet(
      context,
      ownerUserId: contact.isConnection ? contact.ownerUserId : null,
      contactId: contact.isConnection ? null : contact.id,
      allowUploadToContact: !contact.isConnection,
      initialProfile: CompanyProfileSummaryModel(
        ownerUserId: contact.ownerUserId ?? contact.userId,
        contactId: contact.isConnection ? null : contact.id,
        sourceType: contact.sourceType,
        contactName: contact.fullName,
        businessName: contact.company,
        username: contact.username,
        headline: contact.designation,
        businessCategories: contact.businessCategories,
        mobileNumber: contact.primaryPhone,
        additionalMobileNumbers: contact.phoneNumbers.length > 1
            ? contact.phoneNumbers.sublist(1)
            : const [],
        businessAddress: contact.address,
        area: contact.area,
        plotNo: contact.plotNo,
        website: contact.website,
        email: contact.email,
        googleMapsLink: contact.mapUrl,
      ),
      onMessageTap: contact.isConnection && contact.ownerUserId != null
          ? () {
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => PrivateChatPage(
                    targetUser: PublicUserProfile(
                      id: contact.ownerUserId!,
                      fullName: contact.fullName,
                      username: contact.username,
                      email: contact.email,
                      headline: contact.designation,
                      company: contact.company,
                      relationshipStatus: 'CONNECTED',
                      connectionId: contact.connectionId,
                    ),
                  ),
                ),
              );
            }
          : null,
      onUploadedRefresh: () => provider.loadMapContacts(force: true),
    );
  }

  void _recenterMap(MapProvider provider) {
    final target = provider.initialMapCenter;
    final zoom = provider.userPosition != null ? 11.8 : 11.5;
    _mapController.move(target, zoom);
  }

  Future<void> _openAddContact(MapProvider provider) async {
    final created = await Navigator.of(context).push<SavedScannedContact>(
      MaterialPageRoute<SavedScannedContact>(
        builder: (_) => AddContactPage(tileProvider: widget.tileProvider),
      ),
    );
    if (created == null || !mounted) return;

    await provider.loadMapContacts(force: true);
    if (!mounted) return;

    final matches = provider.listContacts.where((c) => c.id == created.id);
    if (matches.isNotEmpty) {
      final mapContact = matches.first;
      if (mapContact.hasCoordinates) {
        provider.setViewMode(MapViewMode.map);
        provider.selectContact(mapContact);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _mapController.move(mapContact.latLng!, 14.5);
          }
        });
      }
      if (mapContact.needsPrecisionUpgrade) {
        Future<void>.delayed(const Duration(seconds: 8), () async {
          if (!mounted) return;
          await provider.loadMapContacts(force: true);
        });
      }
    }
    _showSnackBar('${created.fullName} added to Contacts & Map.');
  }

  Future<void> _scanLeadQr(MapProvider provider) async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => const QrScannerPage(),
      ),
    );
    if (raw == null || !mounted) return;

    final token = MapProvider.extractShareTokenFromQr(raw);
    if (token == null || token.isEmpty) {
      _showSnackBar('Unrecognized AIx Connect QR code.', isError: true);
      return;
    }

    final ok = await provider.openSharedLeadByToken(token);
    if (!mounted) return;
    if (!ok) {
      _showSnackBar(
        provider.errorMessage ?? 'Lead not found for this QR code.',
        isError: true,
      );
      return;
    }
    final opened = provider.selectedContact;
    if (opened != null && opened.hasCoordinates) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _mapController.move(opened.latLng!, 15.0);
        }
      });
    } else if (opened != null) {
      _showSnackBar('${opened.fullName} loaded (no GPS coordinates yet).');
    }
  }

  Future<void> _handleFetchLeadFinderLeads(MapProvider provider) async {
    final ok = await triggerLeadFinderLeadsSync(context);
    if (ok && mounted) {
      _hasAutoFittedPins = false;
      _fitPinsAndUser(provider);
    }
  }

  Future<void> _handleFetchEasyAdServerLeads(MapProvider provider) async {
    final ok = await triggerEasyAdServerLeadsSync(context);
    if (ok && mounted) {
      _hasAutoFittedPins = false;
      _fitPinsAndUser(provider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final provider = context.watch<MapProvider>();
    final lfProvider = watchLeadFinderProviderSafely(context);
    final easProvider = watchEasyAdServerProviderSafely(context);
    final canAskNetwork = auth.user?.canUseAskMyNetwork ?? false;

    if (provider.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleSessionExpired();
      });
    }

    final pins = provider.mapPinContacts;
    final listItems = provider.listContacts;
    final showAskResults = canAskNetwork && provider.hasAskedNetwork;

    return Column(
      children: [
        if (!showAskResults)
          _MapControlsHeader(
            provider: provider,
            searchController: _searchController,
            pinCount: pins.length,
            totalCount: listItems.length,
            onScanQrTap: () => _scanLeadQr(provider),
            onAddContactTap: () => _openAddContact(provider),
            onRefreshTap: () async {
              _lastAutoCenteredUserPos = null;
              _hasAutoFittedPins = false;
              await Future.wait([
                provider.detectUserLocation(),
                provider.loadMapContacts(force: true),
              ]);
              if (mounted) {
                _syncCameraAfterLoad(provider);
              }
            },
            isSyncingLeadFinder: lfProvider?.isSyncing ?? false,
            leadFinderStatus: lfProvider?.status,
            onFetchLeadFinderTap: (lfProvider?.hasAccess ?? false)
                ? () => _handleFetchLeadFinderLeads(provider)
                : null,
            isSyncingEasyAdServer: easProvider?.isSyncing ?? false,
            onFetchEasyAdServerTap: (easProvider?.hasAccess ?? false)
                ? () => _handleFetchEasyAdServerLeads(provider)
                : null,
          ),
        if (!showAskResults &&
            lfProvider?.status != null &&
            lfProvider!.status!.enrichmentInProgress)
          _LeadFinderEnrichmentBanner(status: lfProvider.status!),
        if (canAskNetwork)
          AskMyNetworkCard(
            controller: _askNetworkController,
            isExpanded: _isAskNetworkExpanded,
            isSearching: provider.isAskingNetwork,
            onToggleExpand: () {
              setState(() => _isAskNetworkExpanded = !_isAskNetworkExpanded);
            },
            onSubmitSearch: (query) {
              FocusScope.of(context).unfocus();
              provider.searchAskNetwork(query);
            },
            onClearSearch: () {
              _askNetworkController.clear();
              provider.clearAskNetwork();
              setState(() {});
            },
          ),
        if (!showAskResults &&
            provider.locationStatus != UserLocationStatus.granted &&
            provider.locationStatus != UserLocationStatus.initial &&
            provider.locationStatus != UserLocationStatus.loading &&
            provider.locationMessage != null)
          _LocationPermissionBanner(
            status: provider.locationStatus,
            message: provider.locationMessage!,
            onRetry: () async {
              await provider.detectUserLocation();
              if (mounted) _syncCameraAfterLoad(provider);
            },
            onOpenSettings: () async {
              if (provider.locationStatus ==
                  UserLocationStatus.serviceDisabled) {
                await Geolocator.openLocationSettings();
              } else {
                await Geolocator.openAppSettings();
              }
            },
          ),
        if (!showAskResults && provider.errorMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.error.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                provider.errorMessage!,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        Expanded(
          child: showAskResults
              ? AskMyNetworkResultsView(
                  provider: provider,
                  onBackToMap: () => provider.clearAskNetwork(),
                  onShowAllOnMap: () {
                    provider.showAskResultsOnMap(provider.askNetworkResults);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _fitPinsAndUser(provider);
                    });
                  },
                  onShowItemOnMap: (item) {
                    provider.showAskResultsOnMap(
                      provider.askNetworkResults,
                      focusItem: item,
                    );
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      if (item.hasCoordinates && _mapReady) {
                        _mapController.move(
                          LatLng(item.latitude!, item.longitude!),
                          14.0,
                        );
                      } else {
                        _fitPinsAndUser(provider);
                      }
                    });
                  },
                  onMessageConnection: (item) {
                    if (item.userId == null) return;
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => PrivateChatPage(
                          targetUser: PublicUserProfile(
                            id: item.userId!,
                            fullName: item.contactName,
                            username: item.username,
                            email: item.email,
                            headline: item.businessCategories.join(' • '),
                            company: item.businessName,
                            relationshipStatus: 'CONNECTED',
                            connectionId: item.connectionId,
                          ),
                        ),
                      ),
                    );
                  },
                )
              : provider.viewMode == MapViewMode.map
                  ? _buildMapView(provider, pins)
                  : _buildListView(provider, listItems),
        ),
      ],
    );
  }

  List<Marker> _buildContactMarkers(
    MapProvider provider,
    List<MapContact> pins,
    LatLng? userPos,
    MapContact? selected,
  ) {
    final markers = <Marker>[];
    final effectiveZoom = _mapReady ? _mapController.camera.zoom : _currentZoom;
    final shouldCluster = pins.length > 15 && effectiveZoom < 15.2;

    if (shouldCluster) {
      final thresholdDeg = (180.0 / math.pow(2, effectiveZoom)) * 0.55;
      final clusters = <List<MapContact>>[];
      for (final c in pins) {
        List<MapContact>? target;
        for (final cluster in clusters) {
          final anchor = cluster.first;
          if ((anchor.latitude! - c.latitude!).abs() <= thresholdDeg &&
              (anchor.longitude! - c.longitude!).abs() <= thresholdDeg) {
            target = cluster;
            break;
          }
        }
        if (target != null) {
          target.add(c);
        } else {
          clusters.add(<MapContact>[c]);
        }
      }

      for (final group in clusters) {
        if (group.length == 1) {
          final contact = group.first;
          final isSelected = selected?.id == contact.id;
          final inRadius = userPos == null || provider.isWithinRadius(contact);
          markers.add(
            Marker(
              point: contact.latLng!,
              width: isSelected ? 48 : 42,
              height: isSelected ? 48 : 42,
              child: GestureDetector(
                onTap: () {
                  provider.selectContact(contact);
                  _mapController.move(
                    contact.latLng!,
                    _mapController.camera.zoom < 13
                        ? 13.5
                        : _mapController.camera.zoom,
                  );
                },
                child: _ContactPinMarker(
                  contact: contact,
                  isSelected: isSelected,
                  isWithinRadius: inRadius,
                ),
              ),
            ),
          );
          continue;
        }

        double sumLat = 0;
        double sumLng = 0;
        for (final c in group) {
          sumLat += c.latitude!;
          sumLng += c.longitude!;
        }
        final center = LatLng(sumLat / group.length, sumLng / group.length);
        final hasLeadFinder = group.any((c) => c.isLeadFinder);
        final hasSelected =
            selected != null && group.any((c) => c.id == selected.id);

        markers.add(
          Marker(
            point: center,
            width: 48,
            height: 48,
            child: GestureDetector(
              onTap: () => _handleContactClusterTap(provider, group),
              child: _ContactClusterMarker(
                count: group.length,
                hasLeadFinder: hasLeadFinder,
                isHighlighted: hasSelected,
              ),
            ),
          ),
        );
      }
      return markers;
    }

    final coordGroups = <String, List<MapContact>>{};
    for (final c in pins) {
      final key =
          '${c.latitude!.toStringAsFixed(4)},${c.longitude!.toStringAsFixed(4)}';
      coordGroups.putIfAbsent(key, () => <MapContact>[]).add(c);
    }

    for (final group in coordGroups.values) {
      for (int i = 0; i < group.length; i++) {
        final contact = group[i];
        var displayPoint = contact.latLng!;
        // Spread overlapping pins slightly (~25m) so none are hidden underneath another
        if (group.length > 1) {
          final angle = (2 * math.pi * i) / group.length;
          const offsetDeg = 0.00025;
          displayPoint = LatLng(
            displayPoint.latitude + offsetDeg * math.sin(angle),
            displayPoint.longitude + offsetDeg * math.cos(angle),
          );
        }
        final isSelected = selected?.id == contact.id;
        final inRadius = userPos == null || provider.isWithinRadius(contact);

        markers.add(
          Marker(
            point: displayPoint,
            width: isSelected ? 48 : 42,
            height: isSelected ? 48 : 42,
            child: GestureDetector(
              onTap: () {
                provider.selectContact(contact);
                _mapController.move(
                  displayPoint,
                  _mapController.camera.zoom < 13
                      ? 13.5
                      : _mapController.camera.zoom,
                );
              },
              child: _ContactPinMarker(
                contact: contact,
                isSelected: isSelected,
                isWithinRadius: inRadius,
              ),
            ),
          ),
        );
      }
    }
    return markers;
  }

  void _handleContactClusterTap(
    MapProvider provider,
    List<MapContact> group,
  ) {
    final lats = group.map((c) => c.latitude!).toList();
    final lngs = group.map((c) => c.longitude!).toList();
    final spanLat = lats.reduce(math.max) - lats.reduce(math.min);
    final spanLng = lngs.reduce(math.max) - lngs.reduce(math.min);
    final almostSameSpot = spanLat < 0.0025 && spanLng < 0.0025;
    final effectiveZoom = _mapReady ? _mapController.camera.zoom : _currentZoom;

    if (almostSameSpot || (effectiveZoom >= 13.2 && group.length <= 15)) {
      _showContactClusterSheet(provider, group);
      return;
    }

    try {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: group.map((c) => c.latLng!).toList(),
          padding: const EdgeInsets.all(64),
          maxZoom: 15.5,
        ),
      );
    } catch (_) {
      _showContactClusterSheet(provider, group);
    }
  }

  void _showContactClusterSheet(
    MapProvider provider,
    List<MapContact> group,
  ) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.borderLight,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                '${group.length} Leads / Contacts in this area',
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: group.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final c = group[i];
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.borderLight),
                      ),
                      leading: CircleAvatar(
                        backgroundColor:
                            AppColors.indigoPrimary.withValues(alpha: 0.12),
                        child: Text(
                          c.fullName.isNotEmpty
                              ? c.fullName[0].toUpperCase()
                              : 'L',
                          style: const TextStyle(
                            color: AppColors.indigoPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      title: Text(
                        c.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          c.sourceDisplayLabel,
                          if (c.company.isNotEmpty) c.company,
                          if (c.primaryPhone.isNotEmpty) c.primaryPhone,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        provider.selectContact(c);
                        if (c.hasCoordinates) {
                          _mapController.move(c.latLng!, 15.0);
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<EventModel> _watchMapEventsSafely(BuildContext context) {
    try {
      return context.watch<EventsProvider>().mapEvents;
    } on ProviderNotFoundException {
      return const [];
    }
  }

  List<Marker> _buildEventMarkers(List<EventModel> events) {
    if (events.isEmpty) return const [];

    // Lightweight proximity grouping to avoid excessive overlap (~0.0025 deg ≈ 250m)
    const thresholdDeg = 0.0025;
    final clusters = <List<EventModel>>[];
    for (final ev in events) {
      if (!ev.hasCoordinates) continue;
      bool added = false;
      for (final cluster in clusters) {
        final anchor = cluster.first;
        if ((anchor.latitude! - ev.latitude!).abs() < thresholdDeg &&
            (anchor.longitude! - ev.longitude!).abs() < thresholdDeg) {
          cluster.add(ev);
          added = true;
          break;
        }
      }
      if (!added) {
        clusters.add([ev]);
      }
    }

    final markers = <Marker>[];
    for (final cluster in clusters) {
      final first = cluster.first;
      final point = LatLng(first.latitude!, first.longitude!);
      if (cluster.length == 1) {
        markers.add(
          Marker(
            point: point,
            width: 58,
            height: 68,
            alignment: Alignment.topCenter,
            child: GestureDetector(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EventDetailPage(event: first),
                ),
              ),
              child: _EventImagePinMarker(event: first),
            ),
          ),
        );
      } else {
        markers.add(
          Marker(
            point: point,
            width: 66,
            height: 74,
            alignment: Alignment.topCenter,
            child: GestureDetector(
              onTap: () => _showEventClusterSheet(cluster),
              child: _EventImagePinMarker(
                event: first,
                clusterCount: cluster.length,
              ),
            ),
          ),
        );
      }
    }
    return markers;
  }

  void _showEventClusterSheet(List<EventModel> events) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.borderLight,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                '${events.length} Events at this location',
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: events.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final ev = events[i];
                    final coverUrl = AppConfig.resolveUrl(ev.coverImageUrl);
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.borderLight),
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: coverUrl.isNotEmpty
                            ? Image.network(
                                coverUrl,
                                width: 46,
                                height: 46,
                                fit: BoxFit.cover,
                                cacheWidth: 120,
                                errorBuilder: (_, _, _) => Container(
                                  width: 46,
                                  height: 46,
                                  color: AppColors.indigoPrimary
                                      .withValues(alpha: 0.12),
                                  child: const Icon(
                                    Icons.event_rounded,
                                    color: AppColors.indigoPrimary,
                                  ),
                                ),
                              )
                            : Container(
                                width: 46,
                                height: 46,
                                color: AppColors.indigoPrimary
                                    .withValues(alpha: 0.12),
                                child: const Icon(
                                  Icons.event_rounded,
                                  color: AppColors.indigoPrimary,
                                ),
                              ),
                      ),
                      title: Text(
                        ev.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        ev.locationText.isNotEmpty
                            ? ev.locationText
                            : 'by ${ev.creatorName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => EventDetailPage(event: ev),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMapView(MapProvider provider, List<MapContact> pins) {
    final userPos = provider.userPosition;
    final center = provider.initialMapCenter;
    final selected = provider.selectedContact;
    final mapEvents = _watchMapEventsSafely(context);
    final circlePoints = userPos != null
        ? MapProvider.buildGeodesicCircle(
            userPos,
            radiusKm: MapProvider.defaultRadiusKm,
          )
        : const <LatLng>[];

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: center,
            initialZoom: userPos != null ? 11.8 : 11.0,
            onMapReady: () {
              _mapReady = true;
              if (mounted) {
                _syncCameraAfterLoad(context.read<MapProvider>());
              }
            },
            onPositionChanged: (camera, _) {
              if (pins.length > 15 &&
                  (camera.zoom - _currentZoom).abs() >= 0.25 &&
                  mounted) {
                setState(() => _currentZoom = camera.zoom);
              }
            },
            onTap: (_, _) => provider.selectContact(null),
            onLongPress: (_, latLng) {
              provider.setManualUserLocation(latLng);
              _lastAutoCenteredUserPos = latLng;
              _showSnackBar(
                'Center location set (${latLng.latitude.toStringAsFixed(4)}, ${latLng.longitude.toStringAsFixed(4)}). 7 km circle updated.',
              );
            },
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.aixconnect.app',
              tileProvider: widget.tileProvider ?? NetworkTileProvider(),
            ),
            if (circlePoints.isNotEmpty)
              PolygonLayer(
                polygons: [
                  Polygon(
                    points: circlePoints,
                    color: AppColors.ceruleanAccent.withValues(alpha: 0.14),
                    borderColor: AppColors.ceruleanAccent,
                    borderStrokeWidth: 2,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (userPos != null)
                  Marker(
                    point: userPos,
                    width: 44,
                    height: 44,
                    child: Container(
                      decoration: BoxDecoration(
                        color: provider.isManualLocation
                            ? AppColors.magentaRose
                            : AppColors.ceruleanAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.my_location_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ..._buildContactMarkers(provider, pins, userPos, selected),
                ..._buildEventMarkers(mapEvents),
              ],
            ),
          ],
        ),
        Positioned(
          top: 12,
          right: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FloatingActionButton.small(
                heroTag: 'recenter_map_btn',
                tooltip: 'Center on my location',
                backgroundColor: AppColors.surfaceWhite,
                foregroundColor: AppColors.indigoPrimary,
                onPressed: () => _recenterMap(provider),
                child: const Icon(Icons.my_location_rounded),
              ),
              if (pins.isNotEmpty) ...[
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'fit_all_pins_btn',
                  tooltip: 'Show all contact pins',
                  backgroundColor: AppColors.surfaceWhite,
                  foregroundColor: AppColors.ceruleanAccent,
                  onPressed: () => _fitPinsAndUser(provider),
                  child: const Icon(Icons.zoom_out_map_rounded),
                ),
              ],
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'add_contact_map_btn',
                tooltip: 'Add contact manually',
                backgroundColor: AppColors.indigoPrimary,
                foregroundColor: Colors.white,
                onPressed: () => _openAddContact(provider),
                child: const Icon(Icons.person_add_alt_1_rounded),
              ),
              if (provider.isManualLocation) ...[
                const SizedBox(height: 8),
                ActionChip(
                  backgroundColor: AppColors.surfaceWhite,
                  avatar: const Icon(
                    Icons.gps_fixed_rounded,
                    size: 16,
                    color: AppColors.ceruleanAccent,
                  ),
                  label: const Text(
                    'Use GPS',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  onPressed: () async {
                    _lastAutoCenteredUserPos = null;
                    await provider.detectUserLocation();
                    if (mounted) _syncCameraAfterLoad(provider);
                  },
                ),
              ],
              if (provider.unresolvedCount > 0 || provider.impreciseCount > 0) ...[
                const SizedBox(height: 8),
                ActionChip(
                  backgroundColor: AppColors.surfaceWhite,
                  avatar: provider.isEnriching
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.add_location_alt_outlined,
                          size: 16,
                          color: AppColors.indigoPrimary,
                        ),
                  label: Text(
                    provider.unresolvedCount > 0
                        ? 'Geocode ${provider.unresolvedCount}'
                        : 'Verify ${provider.impreciseCount} Pin${provider.impreciseCount == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  onPressed: provider.isEnriching
                      ? null
                      : () async {
                          final updated =
                              await provider.enrichMissingLocations(
                            runPlaywright: true,
                          );
                          _showSnackBar('Verified location for $updated contact(s).');
                          if (mounted) _fitPinsAndUser(provider);
                        },
                ),
              ],
            ],
          ),
        ),
        if (selected == null && userPos != null)
          Positioned(
            left: 12,
            bottom: 12,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceWhite.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.10),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: const Text(
                  'Tip: Long-press map to adjust your 7 km center',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        if (provider.isLoading)
          const Positioned(
            top: 12,
            left: 12,
            child: Card(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('Loading pins...', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        if (selected != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: _SelectedContactMapCard(
                contact: selected,
                distanceKm: provider.distanceKmFor(selected),
                isWithinRadius: userPos != null && provider.isWithinRadius(selected),
                isLocating: provider.locatingContactId == selected.id,
                onClose: () => provider.selectContact(null),
                onCall: () => _callContact(selected),
                onDirections: () => _openDirections(selected),
                onOpenGoogleMaps: () => _openInGoogleMaps(selected),
                onOpenProfileMedia: () => _openProfileAndMedia(selected),
                onLocate: () async {
                  final ok = await provider.locateSingleContact(selected.id);
                  if (!mounted) return;
                  if (ok) {
                    final refreshed = provider.selectedContact;
                    if (refreshed != null && refreshed.hasCoordinates) {
                      _mapController.move(refreshed.latLng!, 14.5);
                    }
                    _showSnackBar('Exact pin & Google Maps link updated.');
                  }
                },
                onShowQr: selected.effectiveShareUrl.isNotEmpty
                    ? () => showLeadQrSheet(
                          context,
                          fullName: selected.fullName,
                          company: selected.company,
                          plotAndArea: selected.plotAndAreaLabel,
                          shareUrl: selected.effectiveShareUrl,
                        )
                    : null,
                isSharedNotSaved: provider.isSharedLeadNotSaved(selected),
                isSavingShared: provider.isSavingSharedLead,
                onSaveSharedLead: () async {
                  final saved = await provider.saveActiveSharedLead();
                  if (!mounted) return;
                  if (saved != null) {
                    try {
                      context.read<ContactsProvider>().loadContacts(force: true);
                      context.read<DashboardProvider>().loadDashboard(force: true);
                    } catch (_) {}
                    _showSnackBar('${saved.fullName} saved to My Contacts!');
                  }
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildListView(MapProvider provider, List<MapContact> items) {
    if (provider.isLoading && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.location_off_outlined,
                size: 46,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 10),
              const Text(
                'No matching contacts found',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Try clearing your Area/Plot filters or scan a visiting card.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              if (provider.selectedArea != null ||
                  provider.selectedPlot != null ||
                  provider.searchQuery.isNotEmpty) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () {
                    _searchController.clear();
                    provider.clearFilters();
                  },
                  child: const Text('Clear Filters'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final grouped = <String, List<MapContact>>{};
    for (final c in items) {
      final key = provider.listGroupingMode == ListGroupingMode.areaWise
          ? (c.area.isNotEmpty ? c.area : 'Unassigned Area')
          : (c.plotNo.isNotEmpty ? c.plotNo : 'Unassigned Plot');
      grouped.putIfAbsent(key, () => <MapContact>[]).add(c);
    }

    final groupKeys = grouped.keys.toList()
      ..sort((a, b) {
        final aUn = a.startsWith('Unassigned');
        final bUn = b.startsWith('Unassigned');
        if (aUn != bUn) return aUn ? 1 : -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Row(
            children: [
              const Text(
                'Group by:',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Area-Wise'),
                selected:
                    provider.listGroupingMode == ListGroupingMode.areaWise,
                onSelected: (_) =>
                    provider.setListGroupingMode(ListGroupingMode.areaWise),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Plot-Wise'),
                selected:
                    provider.listGroupingMode == ListGroupingMode.plotWise,
                onSelected: (_) =>
                    provider.setListGroupingMode(ListGroupingMode.plotWise),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
            itemCount: groupKeys.length,
            itemBuilder: (context, index) {
              final groupTitle = groupKeys[index];
              final groupContacts = grouped[groupTitle]!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 8),
                    child: Row(
                      children: [
                        Icon(
                          provider.listGroupingMode == ListGroupingMode.areaWise
                              ? Icons.location_city_rounded
                              : Icons.grid_view_rounded,
                          size: 17,
                          color: AppColors.indigoPrimary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            groupTitle,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '${groupContacts.length}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.indigoPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...groupContacts.map((contact) {
                    final dist = provider.distanceKmFor(contact);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _MapListContactTile(
                        contact: contact,
                        distanceKm: dist,
                        isWithinRadius: provider.userPosition != null &&
                            provider.isWithinRadius(contact),
                        isLocating: provider.locatingContactId == contact.id,
                        onShowOnMap: contact.hasCoordinates
                            ? () {
                                provider.setViewMode(MapViewMode.map);
                                provider.selectContact(contact);
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) {
                                    if (mounted) {
                                      _mapController.move(
                                        contact.latLng!,
                                        14.0,
                                      );
                                    }
                                  },
                                );
                              }
                            : null,
                        onLocate: () async {
                          final ok =
                              await provider.locateSingleContact(contact.id);
                          if (ok) {
                            _showSnackBar('Location resolved.');
                          }
                        },
                        onCall: () => _callContact(contact),
                        onDirections: () => _openDirections(contact),
                        onOpenGoogleMaps: () => _openInGoogleMaps(contact),
                        onOpenProfileMedia: () => _openProfileAndMedia(contact),
                      ),
                    );
                  }),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MapControlsHeader extends StatelessWidget {
  const _MapControlsHeader({
    required this.provider,
    required this.searchController,
    required this.pinCount,
    required this.totalCount,
    required this.onScanQrTap,
    required this.onAddContactTap,
    required this.onRefreshTap,
    this.isSyncingLeadFinder = false,
    this.leadFinderStatus,
    this.onFetchLeadFinderTap,
    this.isSyncingEasyAdServer = false,
    this.onFetchEasyAdServerTap,
  });

  final MapProvider provider;
  final TextEditingController searchController;
  final int pinCount;
  final int totalCount;
  final VoidCallback onScanQrTap;
  final VoidCallback onAddContactTap;
  final VoidCallback onRefreshTap;
  final bool isSyncingLeadFinder;
  final UserLeadFinderStatus? leadFinderStatus;
  final VoidCallback? onFetchLeadFinderTap;
  final bool isSyncingEasyAdServer;
  final VoidCallback? onFetchEasyAdServerTap;

  @override
  Widget build(BuildContext context) {
    final inRadiusCount = provider.withinRadiusCount;

    return Container(
      color: AppColors.surfaceWhite,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Plot & Area Map',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      provider.viewMode == MapViewMode.map
                          ? (provider.userPosition != null &&
                                  provider.filterWithinRadius
                              ? '$pinCount pins within 7 km'
                              : '$pinCount pins mapped ($totalCount total • $inRadiusCount in 7 km)')
                          : '$totalCount contacts in list',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SegmentedButton<MapViewMode>(
                segments: const [
                  ButtonSegment(
                    value: MapViewMode.map,
                    icon: Icon(Icons.map_outlined, size: 16),
                    label: Text('Map'),
                  ),
                  ButtonSegment(
                    value: MapViewMode.list,
                    icon: Icon(Icons.view_list_rounded, size: 16),
                    label: Text('List'),
                  ),
                ],
                selected: {provider.viewMode},
                onSelectionChanged: (selection) {
                  provider.setViewMode(selection.first);
                },
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                tooltip: 'Scan Lead QR',
                icon: const Icon(
                  Icons.qr_code_scanner_rounded,
                  color: AppColors.indigoPrimary,
                ),
                onPressed: onScanQrTap,
              ),
              IconButton(
                tooltip: 'Add contact manually',
                icon: const Icon(
                  Icons.person_add_alt_1_rounded,
                  color: AppColors.indigoPrimary,
                ),
                onPressed: onAddContactTap,
              ),
              IconButton(
                tooltip: 'Refresh location & pins',
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: AppColors.indigoPrimary,
                ),
                onPressed: provider.isLoading ? null : onRefreshTap,
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: searchController,
            onChanged: provider.setSearchQuery,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search contacts, plot, area, or company...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: provider.searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        searchController.clear();
                        provider.setSearchQuery('');
                      },
                    )
                  : null,
            ),
          ),
          if (onFetchLeadFinderTap != null || onFetchEasyAdServerTap != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (onFetchLeadFinderTap != null)
                  FilledButton.icon(
                    onPressed:
                        isSyncingLeadFinder ? null : onFetchLeadFinderTap,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.magentaRose,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: isSyncingLeadFinder
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.travel_explore_rounded, size: 18),
                    label: Text(
                      isSyncingLeadFinder
                          ? 'Fetching LeadFinder Leads...'
                          : 'Fetch LeadFinder Leads',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                if (onFetchEasyAdServerTap != null)
                  FilledButton.icon(
                    onPressed:
                        isSyncingEasyAdServer ? null : onFetchEasyAdServerTap,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.ceruleanAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: isSyncingEasyAdServer
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.campaign_rounded, size: 18),
                    label: Text(
                      isSyncingEasyAdServer
                          ? 'Fetching EasyAdServer...'
                          : 'EasyAdServer Leads',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                if (leadFinderStatus != null &&
                    leadFinderStatus!.userLeadsCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.indigoPrimary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${leadFinderStatus!.userLeadsCount} leads',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.indigoPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (provider.hasAskOverlay) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(Icons.filter_alt_outlined, size: 15),
                label: Text('Ask Results (${provider.askOverlayCount})'),
                onDeleted: provider.clearAskOverlay,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LeadFinderEnrichmentBanner extends StatelessWidget {
  const _LeadFinderEnrichmentBanner({required this.status});

  final UserLeadFinderStatus status;

  @override
  Widget build(BuildContext context) {
    final total = status.enrichmentTotal > 0 ? status.enrichmentTotal : 1;
    final completed = status.enrichmentCompleted.clamp(0, total);
    final progress = completed / total;
    final current = status.enrichmentCurrentLead.trim();

    return Container(
      width: double.infinity,
      color: AppColors.indigoPrimary.withValues(alpha: 0.08),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  current.isNotEmpty
                      ? 'Resolving Gemini & Maps link ($completed/${status.enrichmentTotal}): $current'
                      : 'Resolving Gemini & Maps links ($completed/${status.enrichmentTotal})...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.indigoPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: status.enrichmentTotal > 0 ? progress : null,
              minHeight: 4,
            ),
          ),
        ],
      ),
    );
  }
}

class _LocationPermissionBanner extends StatelessWidget {
  const _LocationPermissionBanner({
    required this.status,
    required this.message,
    required this.onRetry,
    required this.onOpenSettings,
  });

  final UserLocationStatus status;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final needsSettings = status == UserLocationStatus.deniedForever ||
        status == UserLocationStatus.serviceDisabled;

    return Container(
      width: double.infinity,
      color: AppColors.amberGold.withValues(alpha: 0.14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          const Icon(
            Icons.location_searching_rounded,
            size: 18,
            color: AppColors.textPrimary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton(
            onPressed: needsSettings ? onOpenSettings : onRetry,
            child: Text(needsSettings ? 'Settings' : 'Retry'),
          ),
        ],
      ),
    );
  }
}

class _ContactPinMarker extends StatelessWidget {
  const _ContactPinMarker({
    required this.contact,
    required this.isSelected,
    required this.isWithinRadius,
  });

  final MapContact contact;
  final bool isSelected;
  final bool isWithinRadius;

  @override
  Widget build(BuildContext context) {
    final bgColor = isSelected
        ? AppColors.magentaRose
        : contact.isConnection
            ? AppColors.success
            : contact.isDiscovered
                ? AppColors.ceruleanAccent
                : isWithinRadius
                    ? AppColors.indigoPrimary
                    : AppColors.amberGold;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: isSelected ? 3 : 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: isSelected ? 8 : 4,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        contact.fullName.isNotEmpty
            ? contact.fullName[0].toUpperCase()
            : 'C',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: isSelected ? 16 : 14,
        ),
      ),
    );
  }
}

class _SelectedContactMapCard extends StatelessWidget {
  const _SelectedContactMapCard({
    required this.contact,
    required this.distanceKm,
    required this.isWithinRadius,
    required this.isLocating,
    required this.onClose,
    required this.onCall,
    required this.onDirections,
    required this.onOpenGoogleMaps,
    required this.onLocate,
    this.onOpenProfileMedia,
    this.onShowQr,
    this.isSharedNotSaved = false,
    this.isSavingShared = false,
    this.onSaveSharedLead,
  });

  final MapContact contact;
  final double? distanceKm;
  final bool isWithinRadius;
  final bool isLocating;
  final VoidCallback onClose;
  final VoidCallback onCall;
  final VoidCallback onDirections;
  final VoidCallback onOpenGoogleMaps;
  final VoidCallback onLocate;
  final VoidCallback? onOpenProfileMedia;
  final VoidCallback? onShowQr;
  final bool isSharedNotSaved;
  final bool isSavingShared;
  final VoidCallback? onSaveSharedLead;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: AppColors.surfaceWhite,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor:
                      AppColors.indigoPrimary.withValues(alpha: 0.12),
                  child: Text(
                    contact.fullName.isNotEmpty
                        ? contact.fullName[0].toUpperCase()
                        : 'C',
                    style: const TextStyle(
                      color: AppColors.indigoPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        contact.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (contact.company.isNotEmpty ||
                          contact.designation.isNotEmpty)
                        Text(
                          [contact.company, contact.designation]
                              .where((s) => s.isNotEmpty)
                              .join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onShowQr != null)
                  IconButton(
                    tooltip: 'Card QR Code',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.qr_code_2_rounded,
                      size: 20,
                      color: AppColors.indigoPrimary,
                    ),
                    onPressed: onShowQr,
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (contact.isConnection)
                  const _TagPill(
                    icon: Icons.people_alt_rounded,
                    label: 'Connected',
                    color: AppColors.success,
                  )
                else if (contact.isLeadFinder)
                  const _TagPill(
                    icon: Icons.auto_awesome_rounded,
                    label: 'LeadFinderAgent',
                    color: AppColors.indigoPrimary,
                  )
                else if (contact.isEasyAdServer)
                  const _TagPill(
                    icon: Icons.campaign_rounded,
                    label: 'EasyAdServer',
                    color: AppColors.ceruleanAccent,
                  )
                else if (contact.isDiscovered)
                  const _TagPill(
                    icon: Icons.travel_explore_rounded,
                    label: 'Discovered',
                    color: AppColors.ceruleanAccent,
                  ),
                if (contact.mediaCount > 0)
                  _TagPill(
                    icon: Icons.folder_outlined,
                    label: '${contact.mediaCount} Media',
                    color: AppColors.indigoPrimary,
                  ),
                if (contact.plotNo.isNotEmpty)
                  _TagPill(
                    icon: Icons.pin_drop_outlined,
                    label: contact.plotNo,
                    color: AppColors.indigoPrimary,
                  ),
                if (contact.area.isNotEmpty)
                  _TagPill(
                    icon: Icons.location_city_rounded,
                    label: contact.area,
                    color: AppColors.success,
                  ),
                if (distanceKm != null)
                  _TagPill(
                    icon: Icons.near_me_outlined,
                    label:
                        '${distanceKm!.toStringAsFixed(2)} km (${isWithinRadius ? 'Within 7 km' : 'Outside 7 km'})',
                    color: isWithinRadius
                        ? AppColors.ceruleanAccent
                        : AppColors.amberGold,
                  ),
                if (contact.hasCoordinates)
                  _TagPill(
                    icon: contact.isExactLocation
                        ? Icons.verified_outlined
                        : Icons.gps_not_fixed_rounded,
                    label: contact.isExactLocation
                        ? 'Exact Pin'
                        : 'Approx. Location',
                    color: contact.isExactLocation
                        ? AppColors.success
                        : AppColors.amberGold,
                  ),
              ],
            ),
            if (contact.primaryPhone.isNotEmpty ||
                contact.email.isNotEmpty ||
                contact.address.isNotEmpty ||
                contact.website.isNotEmpty) ...[
              const SizedBox(height: 8),
              if (contact.primaryPhone.isNotEmpty)
                _CompactMetaRow(
                  icon: Icons.phone_outlined,
                  text: contact.primaryPhone,
                ),
              if (contact.email.isNotEmpty)
                _CompactMetaRow(
                  icon: Icons.mail_outline_rounded,
                  text: contact.email,
                ),
              if (contact.address.isNotEmpty)
                _CompactMetaRow(
                  icon: Icons.location_on_outlined,
                  text: contact.address,
                ),
              if (contact.website.isNotEmpty)
                _CompactMetaRow(
                  icon: Icons.language_rounded,
                  text: contact.website,
                  isLink: true,
                ),
            ],
            if (contact.mapUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.link_rounded,
                    size: 15,
                    color: AppColors.ceruleanAccent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      contact.mapUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.ceruleanAccent,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Re-verify exact pin',
                    visualDensity: VisualDensity.compact,
                    icon: isLocating
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.my_location_rounded,
                            size: 16,
                            color: AppColors.indigoPrimary,
                          ),
                    onPressed: isLocating ? null : onLocate,
                  ),
                ],
              ),
            ],
            if (contact.mapUrl.isEmpty || !contact.isExactLocation) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: isLocating ? null : onLocate,
                  icon: isLocating
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_outlined, size: 15),
                  label: Text(
                    contact.mapUrl.isEmpty
                        ? 'Verify Exact Pin & Google Maps Link'
                        : 'Verify Exact Pin',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onOpenProfileMedia != null)
                  FilledButton.icon(
                    onPressed: onOpenProfileMedia,
                    icon: const Icon(Icons.perm_media_outlined, size: 16),
                    label: Text(
                      contact.mediaCount > 0
                          ? 'Profile & Media (${contact.mediaCount})'
                          : 'Profile & Media',
                    ),
                  ),
                FilledButton.icon(
                  onPressed: onCall,
                  icon: const Icon(Icons.call_outlined, size: 16),
                  label: const Text('Call'),
                ),
                OutlinedButton.icon(
                  onPressed: onDirections,
                  icon: const Icon(Icons.directions_outlined, size: 16),
                  label: const Text('Directions'),
                ),
                OutlinedButton.icon(
                  onPressed: onOpenGoogleMaps,
                  icon: const Icon(Icons.map_outlined, size: 16),
                  label: const Text('Open in Google Maps'),
                ),
                if (isSharedNotSaved && onSaveSharedLead != null)
                  FilledButton.icon(
                    onPressed: isSavingShared ? null : onSaveSharedLead,
                    icon: isSavingShared
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.bookmark_add_outlined, size: 16),
                    label: const Text('Save to My Contacts'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MapListContactTile extends StatelessWidget {
  const _MapListContactTile({
    required this.contact,
    required this.distanceKm,
    required this.isWithinRadius,
    required this.isLocating,
    required this.onShowOnMap,
    required this.onLocate,
    required this.onCall,
    required this.onDirections,
    required this.onOpenGoogleMaps,
    this.onOpenProfileMedia,
  });

  final MapContact contact;
  final double? distanceKm;
  final bool isWithinRadius;
  final bool isLocating;
  final VoidCallback? onShowOnMap;
  final VoidCallback onLocate;
  final VoidCallback onCall;
  final VoidCallback onDirections;
  final VoidCallback onOpenGoogleMaps;
  final VoidCallback? onOpenProfileMedia;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        contact.fullName,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (contact.company.isNotEmpty ||
                          contact.designation.isNotEmpty)
                        Text(
                          [contact.company, contact.designation]
                              .where((s) => s.isNotEmpty)
                              .join(' • '),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onShowOnMap != null)
                  IconButton(
                    tooltip: 'Show pin on map',
                    icon: const Icon(
                      Icons.place_rounded,
                      color: AppColors.indigoPrimary,
                    ),
                    onPressed: onShowOnMap,
                  )
                else
                  TextButton(
                    onPressed: isLocating ? null : onLocate,
                    child: isLocating
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Locate'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (contact.isConnection)
                  const _TagPill(
                    icon: Icons.people_alt_rounded,
                    label: 'Connected',
                    color: AppColors.success,
                  )
                else if (contact.isLeadFinder)
                  const _TagPill(
                    icon: Icons.auto_awesome_rounded,
                    label: 'LeadFinderAgent',
                    color: AppColors.indigoPrimary,
                  )
                else if (contact.isEasyAdServer)
                  const _TagPill(
                    icon: Icons.campaign_rounded,
                    label: 'EasyAdServer',
                    color: AppColors.ceruleanAccent,
                  )
                else if (contact.isDiscovered)
                  const _TagPill(
                    icon: Icons.travel_explore_rounded,
                    label: 'Discovered',
                    color: AppColors.ceruleanAccent,
                  ),
                if (contact.mediaCount > 0)
                  _TagPill(
                    icon: Icons.folder_outlined,
                    label: '${contact.mediaCount} Media',
                    color: AppColors.indigoPrimary,
                  ),
                if (contact.plotNo.isNotEmpty)
                  _TagPill(
                    icon: Icons.pin_drop_outlined,
                    label: contact.plotNo,
                    color: AppColors.indigoPrimary,
                  ),
                if (contact.area.isNotEmpty)
                  _TagPill(
                    icon: Icons.location_city_rounded,
                    label: contact.area,
                    color: AppColors.success,
                  ),
                if (distanceKm != null)
                  _TagPill(
                    icon: Icons.near_me_outlined,
                    label:
                        '${distanceKm!.toStringAsFixed(2)} km (${isWithinRadius ? 'Within 7 km' : 'Outside 7 km'})',
                    color: isWithinRadius
                        ? AppColors.ceruleanAccent
                        : AppColors.amberGold,
                  ),
                if (!contact.hasCoordinates)
                  const _TagPill(
                    icon: Icons.gps_off_rounded,
                    label: 'No GPS coordinates',
                    color: AppColors.textMuted,
                  )
                else if (!contact.isExactLocation)
                  const _TagPill(
                    icon: Icons.gps_not_fixed_rounded,
                    label: 'Approx. Location',
                    color: AppColors.amberGold,
                  ),
              ],
            ),
            if (contact.primaryPhone.isNotEmpty ||
                contact.email.isNotEmpty ||
                contact.website.isNotEmpty) ...[
              const SizedBox(height: 6),
              if (contact.primaryPhone.isNotEmpty)
                _CompactMetaRow(
                  icon: Icons.phone_outlined,
                  text: contact.primaryPhone,
                ),
              if (contact.email.isNotEmpty)
                _CompactMetaRow(
                  icon: Icons.mail_outline_rounded,
                  text: contact.email,
                ),
              if (contact.website.isNotEmpty)
                _CompactMetaRow(
                  icon: Icons.language_rounded,
                  text: contact.website,
                  isLink: true,
                ),
            ],
            if (contact.address.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                contact.address,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (contact.mapUrl.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                contact.mapUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.ceruleanAccent,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onOpenProfileMedia != null)
                  FilledButton.icon(
                    onPressed: onOpenProfileMedia,
                    icon: const Icon(Icons.perm_media_outlined, size: 15),
                    label: Text(
                      contact.mediaCount > 0
                          ? 'Profile & Media (${contact.mediaCount})'
                          : 'Profile & Media',
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: onCall,
                  icon: const Icon(Icons.call_outlined, size: 15),
                  label: const Text('Call'),
                ),
                OutlinedButton.icon(
                  onPressed: onDirections,
                  icon: const Icon(Icons.directions_outlined, size: 15),
                  label: const Text('Directions'),
                ),
                OutlinedButton.icon(
                  onPressed: onOpenGoogleMaps,
                  icon: const Icon(Icons.map_outlined, size: 15),
                  label: const Text('Open in Google Maps'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _EventImagePinMarker extends StatelessWidget {
  const _EventImagePinMarker({
    required this.event,
    this.clusterCount = 1,
  });

  final EventModel event;
  final int clusterCount;

  @override
  Widget build(BuildContext context) {
    final coverUrl = AppConfig.resolveUrl(event.coverImageUrl);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: AppColors.brandSpectrumGradient,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.indigoPrimary.withValues(alpha: 0.30),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13.5),
                child: coverUrl.isNotEmpty
                    ? Image.network(
                        coverUrl,
                        fit: BoxFit.cover,
                        cacheWidth: 140,
                        cacheHeight: 140,
                        errorBuilder: (_, _, _) => _fallback(),
                      )
                    : _fallback(),
              ),
            ),
            CustomPaint(
              size: const Size(14, 8),
              painter: _PinPointerPainter(color: AppColors.indigoPrimary),
            ),
          ],
        ),
        if (clusterCount > 1)
          Positioned(
            top: -4,
            right: -2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.magentaRose,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(
                '$clusterCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _fallback() {
    return Container(
      color: AppColors.indigoPrimary,
      child: const Center(
        child: Icon(
          Icons.event_rounded,
          color: Colors.white,
          size: 24,
        ),
      ),
    );
  }
}

class _PinPointerPainter extends CustomPainter {
  const _PinPointerPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = ui.Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PinPointerPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ContactClusterMarker extends StatelessWidget {
  const _ContactClusterMarker({
    required this.count,
    required this.hasLeadFinder,
    required this.isHighlighted,
  });

  final int count;
  final bool hasLeadFinder;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final bgColor = isHighlighted
        ? AppColors.magentaRose
        : hasLeadFinder
            ? AppColors.indigoPrimary
            : AppColors.ceruleanAccent;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(
            color: bgColor.withValues(alpha: 0.35),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 13.5,
        ),
      ),
    );
  }
}

class _CompactMetaRow extends StatelessWidget {
  const _CompactMetaRow({
    required this.icon,
    required this.text,
    this.isLink = false,
  });

  final IconData icon;
  final String text;
  final bool isLink;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              onTap: isLink
                  ? () {
                      final uri = Uri.tryParse(
                        text.startsWith('http') ? text : 'https://$text',
                      );
                      if (uri != null) {
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    }
                  : null,
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: isLink
                      ? AppColors.ceruleanAccent
                      : AppColors.textSecondary,
                  decoration: isLink ? TextDecoration.underline : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
