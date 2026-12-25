/// The same story for the box in the app and for the database. Each step: who, which ticket, which tear, what happens.
typedef Step = ({String door, String ticket, String tear, String expect});

const story = <Step>[
  (door: 'Front', ticket: 't1', tear: 'a', expect: 'torn'),
  (door: 'Side', ticket: 't1', tear: 'b', expect: 'clash'),
  (door: 'Front', ticket: 't1', tear: 'a', expect: 'again'), // the answer got lost, so it was sent again
  (door: 'Side', ticket: 't1', tear: 'b', expect: 'again'), // so was the clash
  (door: 'Side', ticket: 't2', tear: 'c', expect: 'torn'),
  (door: 'Front', ticket: 't1', tear: 'd', expect: 'clash'), // a third time
  (door: 'Front', ticket: 'nobody', tear: 'e', expect: 'stranger'),
];
const storyTorn = {'t1': 'a', 't2': 'c'}, storyClashes = {'b', 'd'};
