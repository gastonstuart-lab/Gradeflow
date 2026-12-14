/** Equipment pilot: pure reservation rules, intentionally not registered as a callable. */
export type DeviceType = string;
export type EquipmentQuantities = Readonly<Record<DeviceType, number>>;

export interface EquipmentSlot {
  readonly schoolId: string;
  readonly date: string;
  readonly period: number;
}

export interface EquipmentTeacher {
  /** Supplied by a trusted school membership lookup, never by the request body. */
  readonly schoolId: string;
  readonly id: string;
}

export interface SlotBooking {
  readonly id: string;
  readonly teacherId: string;
  readonly classId?: string;
  readonly quantities: EquipmentQuantities;
  readonly status: "reserved" | "cancelled";
}

export interface EquipmentSlotState {
  readonly slot: EquipmentSlot;
  readonly capacity: EquipmentQuantities;
  readonly bookings: Readonly<Record<string, SlotBooking>>;
}

export interface EquipmentReservation {
  readonly id: string;
  /** This must already have been validated against teacher and lesson ownership. */
  readonly classId?: string;
  readonly quantities: EquipmentQuantities;
}

export class EquipmentReservationError extends Error {
  constructor(
    readonly code: "invalid" | "denied" | "conflict" | "capacity",
    message: string,
  ) {
    super(message);
    this.name = "EquipmentReservationError";
  }
}

export const PILOT_MAX_ITEMS = 200;
export const PILOT_MAX_TYPES = 24;
export function validResourceType(value: unknown): value is string {
  return typeof value === "string" && /^[a-z][a-z0-9_-]{0,39}$/.test(value) &&
    !["constructor","prototype","__proto__"].includes(value);
}
const identifier = /^[a-zA-Z0-9_:-]{1,100}$/;

function validId(value: string): boolean {
  return identifier.test(value) && !["constructor", "prototype", "__proto__"].includes(value);
}

export function equipmentSlotKey(slot: EquipmentSlot): string {
  const day = /^\d{4}-\d{2}-\d{2}$/.test(slot.date) ?
    new Date(`${slot.date}T00:00:00Z`) : null;
  if (!validId(slot.schoolId) || !day || Number.isNaN(day.getTime()) ||
      day.toISOString().slice(0, 10) !== slot.date ||
      !Number.isInteger(slot.period) || slot.period < 1 || slot.period > 8) {
    throw new EquipmentReservationError("invalid", "Invalid school date or period.");
  }
  return `${slot.schoolId}/${slot.date}-p${slot.period}`;
}

function assertValues(quantities: EquipmentQuantities): void {
  if (!quantities || typeof quantities !== "object" || Array.isArray(quantities) ||
      Object.keys(quantities).length > PILOT_MAX_TYPES ||
      Object.entries(quantities).some(([type,n]) => !validResourceType(type) ||
        !Number.isSafeInteger(n) || n < 0 || n > PILOT_MAX_ITEMS)) {
    throw new EquipmentReservationError("invalid", "Device quantities must be whole numbers.");
  }
}

function authorize(state: EquipmentSlotState, actor: EquipmentTeacher): void {
  equipmentSlotKey(state.slot);
  if (actor.schoolId !== state.slot.schoolId || !validId(actor.id)) {
    throw new EquipmentReservationError("denied", "Booking is outside the teacher's school.");
  }
}

export function remainingEquipment(state: EquipmentSlotState): EquipmentQuantities {
  assertValues(state.capacity);
  const remaining = {...state.capacity};
  for (const booking of Object.values(state.bookings)) {
    if (booking.status !== "reserved") continue;
    assertValues(booking.quantities);
    for (const [type,quantity] of Object.entries(booking.quantities)) {
      if (!Object.hasOwn(remaining,type)) {
        throw new EquipmentReservationError("conflict", "Booking category no longer exists.");
      }
      remaining[type] -= quantity;
    }
  }
  return Object.fromEntries(Object.entries(remaining).map(([type,n])=>[type,Math.max(0,n)]));
}

export function reserveEquipmentInSlot(
  state: EquipmentSlotState,
  actor: EquipmentTeacher,
  command: EquipmentReservation,
): {state: EquipmentSlotState; booking: SlotBooking} {
  authorize(state, actor);
  assertValues(command.quantities);
  if (!validId(command.id) ||
      (command.classId !== undefined && !validId(command.classId)) ||
      Object.values(command.quantities).every(n => n === 0)) {
    throw new EquipmentReservationError("invalid", "Invalid booking or empty selection.");
  }
  const prior = Object.hasOwn(state.bookings, command.id) ? state.bookings[command.id] : undefined;
  if (prior !== undefined) {
    if (prior.teacherId !== actor.id || prior.classId !== command.classId ||
        [...new Set([...Object.keys(prior.quantities), ...Object.keys(command.quantities)])]
          .some(type => (prior.quantities[type] ?? 0) !== (command.quantities[type] ?? 0))) {
      throw new EquipmentReservationError("conflict", "Booking token was already used.");
    }
    // A retried original request returns even a subsequently cancelled booking,
    // rather than re-acquiring released capacity without a new teacher action.
    return {state, booking: prior};
  }
  const remaining = remainingEquipment(state);
  if (Object.entries(command.quantities).some(([type,n]) => !Object.hasOwn(remaining,type) || n > remaining[type])) {
    throw new EquipmentReservationError("capacity", "Availability changed. Review both device counts.");
  }
  const booking: SlotBooking = {
    id: command.id,
    teacherId: actor.id,
    ...(command.classId !== undefined ? {classId: command.classId} : {}),
    quantities: {...command.quantities},
    status: "reserved",
  };
  return {state: {...state, bookings: {...state.bookings, [booking.id]: booking}}, booking};
}

export function cancelEquipmentInSlot(
  state: EquipmentSlotState,
  actor: EquipmentTeacher,
  bookingId: string,
): EquipmentSlotState {
  authorize(state, actor);
  const booking = validId(bookingId) && Object.hasOwn(state.bookings, bookingId) ?
    state.bookings[bookingId] : undefined;
  if (!booking || booking.teacherId !== actor.id) {
    throw new EquipmentReservationError("denied", "Booking is not owned by this teacher.");
  }
  if (booking.status === "cancelled") return state;
  return {
    ...state,
    bookings: {...state.bookings, [bookingId]: {...booking, status: "cancelled"}},
  };
}