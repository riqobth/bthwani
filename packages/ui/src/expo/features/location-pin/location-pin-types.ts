export type LocationPinPickerProps = {
  label: string;
  locationKey: string;
  latitudeLabel: string;
  longitudeLabel: string;
  disabled: boolean;
  latitude: string;
  longitude: string;
  onSelect: (latitude: string, longitude: string) => void;
  openMapInitially?: boolean;
  compactMap?: boolean;
  onComplete?: () => void;
  onCancel?: () => void;
};
