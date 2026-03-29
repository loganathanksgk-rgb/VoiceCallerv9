// lib/screens/schedule_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import '../db/database_helper.dart';
import '../models/models.dart';
import '../services/campaign_executor.dart';
import '../utils/app_theme.dart';
import '../widgets/shared_widgets.dart';

// ════════════════════════════════════════════════════════════════
// CAMPAIGNS LIST SCREEN
// ════════════════════════════════════════════════════════════════
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});
  @override State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  final _db = DatabaseHelper.instance;
  List<Campaign> _campaigns = [];
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() { _refreshTimer?.cancel(); super.dispose(); }

  Future<void> _load() async {
    final c = await _db.getCampaigns();
    if (mounted) setState(() => _campaigns = c);
  }

  Future<void> _cancel(Campaign c) async {
    await cancelCampaign(c.id!);
    await _db.updateCampaignStatus(c.id!, 'CANCELLED');
    _load();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${c.name}" cancelled')));
  }

  Future<void> _delete(Campaign c) async {
    final ok = await showConfirmDialog(context,
        title: 'Delete Campaign',
        message: 'Delete "${c.name}" and all its call logs?');
    if (!ok) return;
    await cancelCampaign(c.id!);
    await _db.deleteCampaign(c.id!);
    _load();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${c.name}" deleted')));
  }

  @override
  Widget build(BuildContext context) {
    final running = _campaigns.where((c) => c.status == 'RUNNING').toList();
    final pending = _campaigns.where((c) => c.status == 'PENDING').toList();
    final done = _campaigns.where((c) =>
        c.status == 'DONE' || c.status == 'CANCELLED').toList();

    return Scaffold(
      backgroundColor: AppTheme.bgPage,
      body: Column(children: [
        VCHeader(
          title: 'Campaigns',
          subtitle: '${_campaigns.length} total · ${running.length} running',
        ),
        Expanded(
          child: _campaigns.isEmpty
              ? EmptyState(
                  icon: Icons.campaign_outlined,
                  title: 'No campaigns yet',
                  message: 'Schedule a call campaign to send voice messages to your groups',
                  buttonLabel: 'New Campaign',
                  onAction: _openNew,
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  color: AppTheme.primary,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 100),
                    children: [
                      if (running.isNotEmpty) ...[
                        const SectionLabel('RUNNING NOW'),
                        ...running.map((c) => _CampaignCard(
                            campaign: c,
                            onCancel: () => _cancel(c),
                            onDelete: () => _delete(c))),
                      ],
                      if (pending.isNotEmpty) ...[
                        const SectionLabel('SCHEDULED'),
                        ...pending.map((c) => _CampaignCard(
                            campaign: c,
                            onCancel: () => _cancel(c),
                            onDelete: () => _delete(c))),
                      ],
                      if (done.isNotEmpty) ...[
                        const SectionLabel('COMPLETED'),
                        ...done.map((c) => _CampaignCard(
                            campaign: c,
                            onCancel: () => _cancel(c),
                            onDelete: () => _delete(c))),
                      ],
                    ],
                  ),
                ),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNew,
        icon: const Icon(Icons.add),
        label: Text('New Campaign',
            style: GoogleFonts.nunito(fontWeight: FontWeight.w700)),
      ),
    );
  }

  Future<void> _openNew() async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => const NewCampaignScreen()));
    _load();
  }
}

class _CampaignCard extends StatelessWidget {
  final Campaign campaign;
  final VoidCallback onCancel, onDelete;
  const _CampaignCard(
      {required this.campaign, required this.onCancel, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final progress = campaign.totalContacts > 0
        ? campaign.calledCount / campaign.totalContacts
        : 0.0;
    final date = DateFormat('dd MMM, hh:mm a')
        .format(DateTime.fromMillisecondsSinceEpoch(campaign.scheduledAt));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.bgCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: campaign.status == 'RUNNING'
                  ? AppTheme.primary.withOpacity(0.4)
                  : AppTheme.divider),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(campaign.name,
                    style: GoogleFonts.nunito(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary))),
            StatusBadge(status: campaign.status),
            const SizedBox(width: 4),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'cancel') onCancel();
                if (v == 'delete') onDelete();
              },
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              itemBuilder: (_) => [
                if (campaign.status == 'RUNNING' || campaign.status == 'PENDING')
                  const PopupMenuItem(
                      value: 'cancel',
                      child: Row(children: [
                        Icon(Icons.cancel_outlined, size: 18, color: Colors.orange),
                        SizedBox(width: 10),
                        Text('Cancel')
                      ])),
                const PopupMenuItem(
                    value: 'delete',
                    child: Row(children: [
                      Icon(Icons.delete_outline, size: 18, color: Colors.red),
                      SizedBox(width: 10),
                      Text('Delete', style: TextStyle(color: Colors.red))
                    ])),
              ],
              child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.more_vert, color: AppTheme.textHint, size: 20)),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _chip(Icons.group_outlined, campaign.groupName),
            _chip(Icons.mic_none, campaign.voiceNoteName),
            _chip(Icons.schedule, date),
          ]),
          if (campaign.status == 'RUNNING' || campaign.status == 'DONE') ...[
            const SizedBox(height: 12),
            Row(children: [
              Text('${campaign.calledCount} / ${campaign.totalContacts} called',
                  style: GoogleFonts.nunito(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary)),
              const Spacer(),
              Text('${campaign.attendedCount} answered',
                  style: GoogleFonts.nunito(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.success)),
            ]),
            const SizedBox(height: 6),
            VCProgressBar(value: progress, color: AppTheme.primary),
          ],
        ]),
      ),
    );
  }

  Widget _chip(IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
            color: AppTheme.bgPage,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppTheme.divider)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: AppTheme.textSecondary),
          const SizedBox(width: 4),
          Text(label,
              style: GoogleFonts.nunito(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w500),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ]),
      );
}

// ════════════════════════════════════════════════════════════════
// NEW CAMPAIGN SCREEN
// ════════════════════════════════════════════════════════════════
class NewCampaignScreen extends StatefulWidget {
  const NewCampaignScreen({super.key});
  @override State<NewCampaignScreen> createState() => _NewCampaignScreenState();
}

class _NewCampaignScreenState extends State<NewCampaignScreen> {
  final _db = DatabaseHelper.instance;
  final _nameCtrl = TextEditingController();
  final _intervalCtrl = TextEditingController(text: '10');
  final _retriesCtrl = TextEditingController(text: '2');
  final _delayCtrl = TextEditingController(text: '30');

  List<ContactGroup> _groups = [];
  List<VoiceNote> _notes = [];
  ContactGroup? _selectedGroup;
  VoiceNote? _selectedNote;
  DateTime _scheduledAt = DateTime.now().add(const Duration(minutes: 5));
  bool _saving = false;

  @override
  void initState() { super.initState(); _loadData(); }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _intervalCtrl.dispose();
    _retriesCtrl.dispose();
    _delayCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final groups = await _db.getGroups();
    final notes = await _db.getNotes();
    if (mounted) setState(() { _groups = groups; _notes = notes; });
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (ctx, child) => Theme(
          data: Theme.of(ctx).copyWith(
              colorScheme: const ColorScheme.light(primary: AppTheme.primary)),
          child: child!),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt),
      builder: (ctx, child) => Theme(
          data: Theme.of(ctx).copyWith(
              colorScheme: const ColorScheme.light(primary: AppTheme.primary)),
          child: child!),
    );
    if (time == null) return;
    setState(() => _scheduledAt = DateTime(
        date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _requestPermissions() async {
    await Permission.phone.request();
    await Permission.notification.request();
    // Request ignore battery optimizations so alarm fires reliably
    await Permission.ignoreBatteryOptimizations.request();
  }

  Future<void> _schedule() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a campaign name')));
      return;
    }
    if (_selectedGroup == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select a group')));
      return;
    }
    if (_selectedNote == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select a voice note')));
      return;
    }
    if (_scheduledAt.isBefore(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Scheduled time must be in the future')));
      return;
    }

    await _requestPermissions();
    setState(() => _saving = true);

    try {
      final contacts = await _db.getGroupContacts(_selectedGroup!.id!);
      if (contacts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Selected group has no contacts')));
        return;
      }

      final campaign = Campaign(
        name: _nameCtrl.text.trim(),
        groupId: _selectedGroup!.id!,
        groupName: _selectedGroup!.name,
        voiceNoteId: _selectedNote!.id!,
        voiceNoteName: _selectedNote!.name,
        scheduledAt: _scheduledAt.millisecondsSinceEpoch,
        callIntervalSec: int.tryParse(_intervalCtrl.text) ?? 10,
        maxRetries: int.tryParse(_retriesCtrl.text) ?? 2,
        retryDelayMin: int.tryParse(_delayCtrl.text) ?? 30,
        totalContacts: contacts.length,
        status: 'PENDING',
      );

      // Save to DB first to get the ID
      final campaignId = await _db.insertCampaign(campaign);

      // Schedule the exact alarm - fires at _scheduledAt even if phone is asleep
      await scheduleCampaign(campaignId.toInt(), _scheduledAt);

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Campaign scheduled for ${DateFormat('dd MMM hh:mm a').format(_scheduledAt)}'),
          backgroundColor: AppTheme.success,
        ));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateStr =
        DateFormat('EEE, dd MMM yyyy  hh:mm a').format(_scheduledAt);

    return Scaffold(
      backgroundColor: AppTheme.bgPage,
      appBar: AppBar(title: const Text('New Campaign')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── How it works banner ──────────────────────────────
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: AppTheme.infoBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.primary.withOpacity(0.2))),
            child: Row(children: [
              const Icon(Icons.info_outline, color: AppTheme.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                'At the scheduled time, your phone will automatically call each contact one by one using your SIM.',
                style: GoogleFonts.nunito(
                    fontSize: 13, color: AppTheme.primary, height: 1.4),
              )),
            ]),
          ),
          const SizedBox(height: 12),

          // ── Campaign name ────────────────────────────────────
          _section('Campaign Name', [
            TextFormField(
              controller: _nameCtrl,
              style: GoogleFonts.nunito(
                  fontSize: 15, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                hintText: 'e.g. Birthday Greetings, Event Reminder…',
                prefixIcon: Icon(Icons.campaign_outlined),
              ),
            ),
          ]),
          const SizedBox(height: 12),

          // ── Select group ─────────────────────────────────────
          _section('Select Group', [
            if (_groups.isEmpty)
              _warning('No groups found. Create a group first.')
            else
              ..._groups.map((g) {
                final color = AppTheme.groupColors[
                    g.colorIndex % AppTheme.groupColors.length];
                return _SelectTile(
                  icon: Icons.group,
                  iconColor: color,
                  title: g.name,
                  isSelected: _selectedGroup?.id == g.id,
                  onTap: () => setState(() => _selectedGroup = g),
                );
              }),
          ]),
          const SizedBox(height: 12),

          // ── Select voice note ────────────────────────────────
          _section('Select Voice Note', [
            if (_notes.isEmpty)
              _warning('No voice notes found. Record one first.')
            else
              ..._notes.map((n) => _SelectTile(
                    icon: Icons.mic_none,
                    iconColor: AppTheme.primary,
                    title: n.name,
                    subtitle: n.durationFormatted,
                    isSelected: _selectedNote?.id == n.id,
                    onTap: () => setState(() => _selectedNote = n),
                  )),
          ]),
          const SizedBox(height: 12),

          // ── Date & time ──────────────────────────────────────
          _section('Schedule Date & Time', [
            InkWell(
              onTap: _pickDateTime,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: AppTheme.bgElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.border)),
                child: Row(children: [
                  const Icon(Icons.event, color: AppTheme.primary, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(dateStr,
                          style: GoogleFonts.nunito(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary))),
                  const Icon(Icons.edit_outlined,
                      size: 18, color: AppTheme.textHint),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 12),

          // ── Call settings ────────────────────────────────────
          _section('Call Settings', [
            _numField('Seconds between calls', _intervalCtrl,
                Icons.timer_outlined, '3–120'),
            const SizedBox(height: 10),
            _numField('Max retry attempts', _retriesCtrl, Icons.repeat, '1–5'),
            const SizedBox(height: 10),
            _numField('Retry delay (minutes)', _delayCtrl,
                Icons.hourglass_bottom_outlined, '5–240'),
          ]),
          const SizedBox(height: 24),

          ElevatedButton.icon(
            onPressed: _saving ? null : _schedule,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.alarm),
            label: Text(_saving ? 'Scheduling…' : 'Schedule Campaign'),
          ),
          const SizedBox(height: 8),
          Text(
            '⚠️ Keep the app installed and allow battery optimizations exemption for best results.',
            style: GoogleFonts.nunito(
                fontSize: 12, color: AppTheme.textHint, height: 1.4),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: AppTheme.bgCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.divider)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: GoogleFonts.nunito(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textSecondary)),
          const SizedBox(height: 12),
          ...children,
        ]),
      );

  Widget _warning(String msg) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppTheme.warningBg,
            borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          const Icon(Icons.warning_amber, color: AppTheme.warning, size: 18),
          const SizedBox(width: 8),
          Expanded(
              child: Text(msg,
                  style: GoogleFonts.nunito(
                      fontSize: 13, color: AppTheme.warning))),
        ]),
      );

  Widget _numField(
          String label, TextEditingController ctrl, IconData icon, String range) =>
      TextFormField(
        controller: ctrl,
        keyboardType: TextInputType.number,
        style: GoogleFonts.nunito(fontSize: 14),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, size: 20),
          suffixText: '($range)',
          suffixStyle:
              GoogleFonts.nunito(fontSize: 12, color: AppTheme.textHint),
        ),
      );
}

class _SelectTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final bool isSelected;
  final VoidCallback onTap;
  const _SelectTile(
      {required this.icon,
      required this.iconColor,
      required this.title,
      this.subtitle,
      required this.isSelected,
      required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.only(bottom: 6),
          padding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.primaryBg : AppTheme.bgElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: isSelected ? AppTheme.primary : AppTheme.border,
                width: isSelected ? 1.5 : 1),
          ),
          child: Row(children: [
            Icon(icon,
                color: isSelected ? AppTheme.primary : iconColor, size: 20),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: GoogleFonts.nunito(
                          fontSize: 14,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isSelected
                              ? AppTheme.primary
                              : AppTheme.textPrimary)),
                  if (subtitle != null)
                    Text(subtitle!,
                        style: GoogleFonts.nunito(
                            fontSize: 12, color: AppTheme.textSecondary)),
                ])),
            if (isSelected)
              const Icon(Icons.check_circle,
                  color: AppTheme.primary, size: 20),
          ]),
        ),
      );
}
