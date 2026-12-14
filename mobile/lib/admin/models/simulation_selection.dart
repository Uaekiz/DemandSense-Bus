enum SimulationScenario {
  quieter('quieter', 'Quieter', 7),
  normal('normal', 'Normal', 10),
  busier('busier', 'Busier', 20);

  const SimulationScenario(this.wireValue, this.label, this.participantCount);

  final String wireValue;
  final String label;
  final int participantCount;
}

enum SimulationFixture {
  pdf('pdf', 'PDF'),
  markdown('markdown', 'Markdown');

  const SimulationFixture(this.wireValue, this.label);

  final String wireValue;
  final String label;
}
