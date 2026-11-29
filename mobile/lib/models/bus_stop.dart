class BusStop {
  final int id;
  final String name;
  final int sequence;

  const BusStop({required this.id, required this.name, required this.sequence});

  factory BusStop.fromJson(Map<String, dynamic> json) {
    return BusStop(
      id: json['id'] as int,
      name: json['name'] as String,
      sequence: json['sequence'] as int,
    );
  }

  Map<String, dynamic> toJson() {
    return {'id': id, 'name': name, 'sequence': sequence};
  }
}
