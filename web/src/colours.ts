/** The light around a card, by its type. */
const TYPES: Record<string, string> = {
  Fire: '#c4532a',
  Water: '#2f7fc4',
  Grass: '#4c9a3c',
  Lightning: '#b8922a',
  Psychic: '#8a4fb8',
  Fighting: '#a8643c',
  Colorless: '#8a8f94',
  Trainer: '#6f7f8c',
  Energy: '#6f7f8c',
};

export const CELADON = '#2f6a5c';

export const typeColour = (type: string) => TYPES[type] ?? CELADON;
