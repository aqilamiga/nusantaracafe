// ignore_for_file: avoid_types_as_parameter_names, duplicate_ignore, use_build_context_synchronously
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/event_model.dart';
import '../../models/menu_model.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';

class KasirDashboard extends StatefulWidget {
  const KasirDashboard({super.key});

  @override
  State<KasirDashboard> createState() => _KasirDashboardState();
}

void openGoogleCalendar({
  required String title,
  required String description,
  required DateTime startTime,
  required DateTime endTime,
}) async {
  // Format DateTime ke ISO 8601 tanpa pemisah untuk Google Calendar API (YYYYMMDDTHHmmssZ)
  String formatDateTime(DateTime dt) {
    return dt.toUtc().toIso8601String().replaceAll(RegExp(r'[:-]|(\.\d+)'), '');
  }

  final String start = formatDateTime(startTime);
  final String end = formatDateTime(endTime);

  final Uri url = Uri.parse(
    'https://calendar.google.com/calendar/render'
    '?action=TEMPLATE'
    '&text=${Uri.encodeComponent(title)}'
    '&details=${Uri.encodeComponent(description)}'
    '&dates=$start/$end',
  );

  if (await canLaunchUrl(url)) {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  } else {
    throw 'Tidak dapat membuka Google Calendar';
  }
}

class _KasirDashboardState extends State<KasirDashboard> {
  final DatabaseService _dbService = DatabaseService();
  final AuthService _authService = AuthService();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2, // 1. Monitor Pesanan & Antar, 2. Kelola Event
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin Kasir - Kelola Cafe'),
          backgroundColor: Colors.brown,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () async => await _authService.logout(),
            ),
          ],
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.amber,
            tabs: [
              Tab(icon: Icon(Icons.receipt_long), text: 'Pesanan'),
              Tab(icon: Icon(Icons.event), text: 'Kelola Event'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildKasirOrdersTab(), // Tab Monitor Pesanan Siap Antar
            _buildManageEventTab(), // Tab Kelola Event
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _showPOSOrderDialog,
          backgroundColor: Colors.brown,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('Pesanan Baru'),
        ),
      ),
    );
  }

  void _showPOSOrderDialog() {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final tableController = TextEditingController();

    final List<CartItemModel> posCart = [];
    String selectedPayment = 'Cash / Tunai';
    bool isProcessing = false;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            int grandTotal =
                posCart.fold(0, (sum, item) => sum + item.totalPrice);

            return AlertDialog(
              title: const Text('Input Pesanan Kasir (POS)'),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. INPUT NAMA CUSTOMER
                      TextFormField(
                        controller: nameController,
                        decoration: const InputDecoration(
                          labelText: 'Nama Customer',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.person),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 2. INPUT NO HP / ID (UNTUK VALIDASI UNIK)
                      TextFormField(
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Nomor HP / ID Customer',
                          hintText: 'Untuk verifikasi member/guest',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.phone),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 3. INPUT NOMOR MEJA
                      TextFormField(
                        controller: tableController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Nomor Meja',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.table_restaurant),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 4. METODE PEMBAYARAN
                      DropdownButtonFormField<String>(
                        initialValue: selectedPayment,
                        decoration: const InputDecoration(
                          labelText: 'Metode Pembayaran',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.payment),
                        ),
                        items: ['Cash / Tunai', 'QRIS', 'Transfer Bank']
                            .map((m) =>
                                DropdownMenuItem(value: m, child: Text(m)))
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedPayment = val);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      const Divider(thickness: 1.5),

                      // PILIH MENU DARI DATABASE
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Pilih Menu:',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          StreamBuilder<List<MenuModel>>(
                            stream: _dbService.getMenus(),
                            builder: (context, snapshot) {
                              final menus = snapshot.data ?? [];
                              return DropdownButton<MenuModel>(
                                hint: const Text('+ Tambah Item'),
                                items: menus.map((menu) {
                                  return DropdownMenuItem(
                                    value: menu,
                                    child: Text(
                                        '${menu.name} (Rp ${menu.price})'),
                                  );
                                }).toList(),
                                onChanged: (selectedMenu) {
                                  if (selectedMenu != null) {
                                    setDialogState(() {
                                      final index = posCart.indexWhere(
                                          (e) => e.menu.id == selectedMenu.id);
                                      if (index != -1) {
                                        posCart[index].quantity++;
                                      } else {
                                        posCart.add(CartItemModel(
                                            menu: selectedMenu));
                                      }
                                    });
                                  }
                                },
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // LIST KERANJANG BELANJA
                      if (posCart.isEmpty)
                        const Text(
                          'Belum ada menu yang dipilih.',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        )
                      else
                        Column(
                          children: posCart.asMap().entries.map((entry) {
                            int idx = entry.key;
                            CartItemModel item = entry.value;
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(item.menu.name),
                              subtitle: Text(
                                  'Rp ${item.menu.price} x ${item.quantity}'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                        Icons.remove_circle_outline,
                                        size: 18),
                                    onPressed: () {
                                      setDialogState(() {
                                        if (item.quantity > 1) {
                                          item.quantity--;
                                        } else {
                                          posCart.removeAt(idx);
                                        }
                                      });
                                    },
                                  ),
                                  Text('${item.quantity}'),
                                  IconButton(
                                    icon: const Icon(
                                        Icons.add_circle_outline,
                                        size: 18),
                                    onPressed: () {
                                      setDialogState(() => item.quantity++);
                                    },
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        'Total: Rp $grandTotal',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.brown,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: isProcessing
                      ? null
                      : () async {
                          final inputName = nameController.text.trim();
                          final inputPhone = phoneController.text.trim();
                          final inputTable = tableController.text.trim();

                          if (inputTable.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Nomor meja harus diisi!')),
                            );
                            return;
                          }

                          if (posCart.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Pilih minimal 1 menu!')),
                            );
                            return;
                          }

                          setDialogState(() => isProcessing = true);

                          String finalUserId = 'guest_id';
                          String finalUserName =
                              inputName.isEmpty ? 'Guest' : inputName;
                          String customerLabel = 'Guest';

                          // --- PENGECEKAN MEMBER DAN RIWAYAT TRANSAKSI ---
                          if (inputPhone.isNotEmpty || inputName.isNotEmpty) {
                            Query query = FirebaseFirestore.instance
                                .collection('users');

                            if (inputPhone.isNotEmpty) {
                              query =
                                  query.where('phone', isEqualTo: inputPhone);
                            } else {
                              query = query.where('name', isEqualTo: inputName);
                            }

                            final userSnapshot = await query.get();

                            if (userSnapshot.docs.isNotEmpty) {
                              final userDoc = userSnapshot.docs.first;
                              final matchedUid = userDoc.id;
                              final Map<String, dynamic> userData =
                                  userDoc.data() as Map<String, dynamic>;
                              final dbName = userData['name'] ?? inputName;

                              final orderHistorySnapshot =
                                  await FirebaseFirestore.instance
                                      .collection('orders')
                                      .where('userId', isEqualTo: matchedUid)
                                      .get();

                              int orderCount = orderHistorySnapshot.docs.length;

                              if (orderCount > 0) {
                                finalUserId = matchedUid;
                                finalUserName = dbName;
                                customerLabel = 'Member';
                              } else {
                                finalUserName = dbName;
                                customerLabel = 'Guest';
                              }
                            } else {
                              customerLabel = 'Guest';
                            }
                          }

                          final String formattedDisplayName =
                              '$finalUserName ($customerLabel)';

                          try {
                            final formattedItems = posCart.map((item) {
                              return {
                                'menuId': item.menu.id,
                                'name': item.menu.name,
                                'price': item.menu.price,
                                'quantity': item.quantity,
                              };
                            }).toList();

                            await _dbService.createOrder(
                              userId: finalUserId,
                              userName: formattedDisplayName,
                              tableNumber: inputTable,
                              items: formattedItems,
                              totalPrice: grandTotal,
                              paymentMethod: selectedPayment,
                            );

                            if (mounted) {
                              Navigator.pop(dialogContext);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                      'Pesanan atas nama "$formattedDisplayName" berhasil!'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            }
                          } catch (e) {
                            setDialogState(() => isProcessing = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text('Gagal membuat pesanan: $e')),
                            );
                          }
                        },
                  child: isProcessing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Simpan Pesanan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAddEventDialog() {
    final formKey = GlobalKey<FormState>();
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    final quotaController = TextEditingController();

    DateTime selectedDate = DateTime.now().add(const Duration(days: 1));
    TimeOfDay selectedTime = const TimeOfDay(hour: 10, minute: 0);

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Tambah Event Baru'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 1. INPUT JUDUL EVENT
                      TextFormField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: 'Judul Event',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.isEmpty ? 'Wajib diisi' : null,
                      ),
                      const SizedBox(height: 12),

                      // 2. INPUT DESKRIPSI EVENT
                      TextFormField(
                        controller: descriptionController,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Deskripsi Event',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.isEmpty ? 'Wajib diisi' : null,
                      ),
                      const SizedBox(height: 12),

                      // 3. INPUT KUOTA PESERTA
                      TextFormField(
                        controller: quotaController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Kuota Peserta Maksimal',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.isEmpty ? 'Wajib diisi' : null,
                      ),
                      const SizedBox(height: 12),

                      // 4. PILIH TANGGAL EVENT
                      ListTile(
                        shape: RoundedRectangleBorder(
                          side: const BorderSide(color: Colors.grey),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        title: Text(
                          'Tanggal: ${selectedDate.day}/${selectedDate.month}/${selectedDate.year}',
                        ),
                        trailing: const Icon(Icons.calendar_today),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: selectedDate,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );
                          if (picked != null) {
                            setDialogState(() => selectedDate = picked);
                          }
                        },
                      ),
                      const SizedBox(height: 12),

                      // 5. PILIH JAM & MENIT EVENT
                      ListTile(
                        shape: RoundedRectangleBorder(
                          side: const BorderSide(color: Colors.grey),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        title: Text(
                          'Jam Event: ${selectedTime.format(context)}',
                        ),
                        trailing: const Icon(Icons.access_time),
                        onTap: () async {
                          final pickedTime = await showTimePicker(
                            context: context,
                            initialTime: selectedTime,
                          );
                          if (pickedTime != null) {
                            setDialogState(() => selectedTime = pickedTime);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (formKey.currentState!.validate()) {
                      // GABUNGKAN TANGGAL + JAM MENJADI SATU DATETIME
                      final DateTime fullDateTime = DateTime(
                        selectedDate.year,
                        selectedDate.month,
                        selectedDate.day,
                        selectedTime.hour,
                        selectedTime.minute,
                      );

                      final newEvent = EventModel(
                        id: '',
                        title: titleController.text.trim(),
                        description: descriptionController.text.trim(),
                        date: fullDateTime,
                        maxQuota: int.parse(quotaController.text.trim()),
                        registeredUsersCount: 0,
                      );

                      await _dbService.addEvent(newEvent);
                      if (mounted) {
                        Navigator.pop(dialogContext);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Event berhasil dipublikasikan!'),
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('Simpan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildKasirOrdersTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('orders')
          .where(
            'orderStatus',
            whereIn: ['pending', 'cooking', 'ready', 'completed'],
          )
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return const Center(child: Text('Belum ada pesanan masuk.'));
        }

        // Grouping berdasarkan tanggal
        final Map<String, List<QueryDocumentSnapshot>> groupedOrders = {};

        for (var doc in docs) {
          final data = doc.data() as Map<String, dynamic>;
          final Timestamp? timestamp = data['createdAt'] as Timestamp?;
          final DateTime date = timestamp?.toDate() ?? DateTime.now();
          final String dateKey = DateFormat(
            'EEEE, dd MMMM yyyy',
            'id_ID',
          ).format(date);

          if (!groupedOrders.containsKey(dateKey)) {
            groupedOrders[dateKey] = [];
          }
          groupedOrders[dateKey]!.add(doc);
        }

        final dateKeys = groupedOrders.keys.toList();

        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: dateKeys.length,
          itemBuilder: (context, dateIndex) {
            final dateKey = dateKeys[dateIndex];
            final ordersInDate = groupedOrders[dateKey]!;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Tanggal
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.calendar_month,
                        size: 16,
                        color: Colors.brown,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        dateKey,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.brown,
                        ),
                      ),
                    ],
                  ),
                ),
                ...ordersInDate.map((doc) {
                  final orderData = doc.data() as Map<String, dynamic>;
                  final String orderId = doc.id;
                  final String orderStatus =
                      orderData['orderStatus'] ?? 'pending';
                  final String tableNumber = orderData['tableNumber'] ?? '-';
                  final String userName = orderData['userName'] ?? 'Guest';

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(
                        'Meja $tableNumber ($userName) - Rp ${orderData['totalPrice']}',
                      ),
                      subtitle: Text(
                        'Status: ${orderStatus.toUpperCase()} • Payment: ${orderData['paymentMethod']}',
                      ),
                      trailing: _buildKasirActionButton(orderId, orderStatus),
                    ),
                  );
                }),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildKasirActionButton(String orderId, String orderStatus) {
    if (orderStatus == 'pending') {
      return ElevatedButton.icon(
        onPressed: () async {
          try {
            await _dbService.confirmPaymentAndSendToKitchen(orderId);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('Pesanan dikonfirmasi & stok dipotong!')),
              );
            }
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Gagal memotong stok: $e'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          }
        },
        icon: const Icon(Icons.payments),
        label: const Text('Konfirmasi & Kirim Dapur'),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.green,
          foregroundColor: Colors.white,
        ),
      );
    } else if (orderStatus == 'ready') {
      return ElevatedButton.icon(
        onPressed: () async {
          await FirebaseFirestore.instance
              .collection('orders')
              .doc(orderId)
              .update({'orderStatus': 'completed'});
        },
        icon: const Icon(Icons.delivery_dining),
        label: const Text('Selesaikan / Diantar'),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.brown,
          foregroundColor: Colors.white,
        ),
      );
    }

    return Chip(
      label: Text(
        orderStatus == 'cooking' ? 'Sedang Dimasak' : 'Selesai',
        style: const TextStyle(fontSize: 10),
      ),
    );
  }

  // TAB KELOLA EVENT
  Widget _buildManageEventTab() {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            color: Colors.brown.shade50,
            child: const TabBar(
              labelColor: Colors.brown,
              unselectedLabelColor: Colors.grey,
              indicatorColor: Colors.brown,
              tabs: [
                Tab(text: 'Event Mendatang'),
                Tab(text: 'Event Selesai'),
              ],
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _showAddEventDialog,
          backgroundColor: Colors.brown,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_location_alt),
          label: const Text('Tambah Event'),
        ),
        body: StreamBuilder<List<EventModel>>(
          stream: _dbService.getEvents(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final allEvents = snapshot.data ?? [];
            if (allEvents.isEmpty) {
              return const Center(
                child: Text(
                  'Belum ada event. Klik + Tambah Event untuk membuat.',
                ),
              );
            }

            final now = DateTime.now();

            // Filter Event Berdasarkan Tanggal
            final upcomingEvents = allEvents
                .where((e) =>
                    e.date.isAfter(now) || e.date.isAtSameMomentAs(now))
                .toList();
            final pastEvents =
                allEvents.where((e) => e.date.isBefore(now)).toList();

            return TabBarView(
              children: [
                _buildEventList(upcomingEvents, isPast: false),
                _buildEventList(pastEvents, isPast: true),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildEventList(List<EventModel> events, {required bool isPast}) {
    if (events.isEmpty) {
      return Center(
        child: Text(
          isPast
              ? 'Belum ada event yang selesai.'
              : 'Tidak ada event mendatang.',
          style: const TextStyle(color: Colors.grey),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: events.length,
      itemBuilder: (context, index) {
        final event = events[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          color: isPast ? Colors.grey.shade100 : Colors.white,
          child: ListTile(
            title: Text(
              event.title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isPast ? Colors.grey.shade700 : Colors.black,
              ),
            ),
            subtitle: Text(
              '${event.description}\nTanggal: ${event.date.day}/${event.date.month}/${event.date.year}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Chip(
                  backgroundColor: isPast ? Colors.grey.shade300 : null,
                  label: Text(
                    isPast
                        ? 'Selesai (${event.registeredUsersCount} Peserta)'
                        : '${event.registeredUsersCount}/${event.maxQuota} Peserta',
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.people, color: Colors.brown),
                  tooltip: 'Lihat Peserta Join',
                  onPressed: () {
                    _showEventParticipantsDialog(event);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showEventParticipantsDialog(EventModel event) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('Peserta: ${event.title}'),
          content: SizedBox(
            width: double.maxFinite,
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _dbService.getEventParticipants(event.id),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final participants = snapshot.data ?? [];
                if (participants.isEmpty) {
                  return const Text('Belum ada peserta yang Join.');
                }

                return ListView.builder(
                  shrinkWrap: true,
                  itemCount: participants.length,
                  itemBuilder: (context, index) {
                    final p = participants[index];

                    final String userId =
                        p['userId'] ?? p['uid'] ?? p['id'] ?? '';

                    if (userId.isEmpty) {
                      return ListTile(
                        dense: true,
                        leading:
                            const Icon(Icons.person, color: Colors.brown),
                        title: Text(p['userName'] ?? p['name'] ?? 'Guest'),
                        subtitle: Text('Username: ${p['username'] ?? '-'}'),
                      );
                    }

                    return FutureBuilder<DocumentSnapshot>(
                      future: FirebaseFirestore.instance
                          .collection('users')
                          .doc(userId)
                          .get(),
                      builder: (context, userSnapshot) {
                        if (!userSnapshot.hasData ||
                            !userSnapshot.data!.exists) {
                          return ListTile(
                            dense: true,
                            leading:
                                const Icon(Icons.person, color: Colors.grey),
                            title:
                                Text(p['userName'] ?? p['name'] ?? 'Guest'),
                            subtitle: Text('Username: ${p['username'] ?? '-'}'),
                          );
                        }

                        final userData =
                            userSnapshot.data!.data() as Map<String, dynamic>;
                        final String name = userData['name'] ??
                            userData['userName'] ??
                            'Guest';
                        final String username =
                            userData['username'] ?? userData['email'] ?? '-';

                        return ListTile(
                          dense: true,
                          leading:
                              const Icon(Icons.person, color: Colors.brown),
                          title: Text(
                            name,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text('Username: $username'),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }
}

// MODEL PEMBANTU HANYA UNTUK DIALOG KASIR POS
class CartItemModel {
  final MenuModel menu;
  int quantity;

  CartItemModel({required this.menu, this.quantity = 1});

  int get totalPrice => menu.price * quantity;
}