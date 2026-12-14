/** Live production Equipment callable gated by project ID and kill switch env. */
import {getApps,initializeApp} from "firebase-admin/app";
import {HttpsError,onCall} from "firebase-functions/v2/https";
import {EquipmentReservationError} from "./equipment_reservations";
import {EQUIPMENT_LIVE_PROJECT,equipmentLivePermitted,liveEquipmentPilot} from "./equipment_pilot_transactions";

export const equipmentCommand=onCall({region:"us-central1",maxInstances:4,timeoutSeconds:30},
  async request=>{
    if(!equipmentLivePermitted(EQUIPMENT_LIVE_PROJECT,process.env))
      throw new HttpsError("failed-precondition","Equipment Centre is disabled.");
    if(!request.auth) throw new HttpsError("unauthenticated","Sign in is required.");
    const header=request.rawRequest.get("Authorization")??"";
    const match=/^Bearer ([^\s]+)$/.exec(header);
    if(!match) throw new HttpsError("unauthenticated","Sign in is required.");
    const app=getApps().find(a=>a.name==="equipment-live")??
      initializeApp({projectId:EQUIPMENT_LIVE_PROJECT},"equipment-live");
    try {
      // The engine verifies the ID token again, including revocation.
      return await liveEquipmentPilot(app)(match[1],request.data);
    } catch(error) {
      if(error instanceof EquipmentReservationError){
        const code=error.code==="denied"?"permission-denied":
          error.code==="invalid"?"invalid-argument":
          error.code==="capacity"?"resource-exhausted":"failed-precondition";
        throw new HttpsError(code,error.message,{equipmentCode:error.code});
      }
      throw new HttpsError("unavailable","The equipment operation was not confirmed.");
    }
  });
