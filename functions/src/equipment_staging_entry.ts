/** Draft staging-only callable. Deliberately NOT exported from index.ts. */
import {getApps,initializeApp} from "firebase-admin/app";
import {HttpsError,onCall} from "firebase-functions/v2/https";
import {EquipmentReservationError} from "./equipment_reservations";
import {EQUIPMENT_STAGING_PROJECT,equipmentStagingPermitted,stagingEquipmentPilot} from "./equipment_pilot_transactions";

export const equipmentStagingCommand=onCall({region:"us-central1",maxInstances:2,timeoutSeconds:30},
  async request=>{
    // Check environment before initializing an SDK or reading any records.
    if(!equipmentStagingPermitted(EQUIPMENT_STAGING_PROJECT,process.env))
      throw new HttpsError("failed-precondition","Equipment staging is disabled.");
    if(!request.auth) throw new HttpsError("unauthenticated","Sign in is required.");
    const header=request.rawRequest.get("Authorization")??"";
    const match=/^Bearer ([^\s]+)$/.exec(header);
    if(!match) throw new HttpsError("unauthenticated","Sign in is required.");
    const app=getApps().find(a=>a.name==="equipment-staging")??
      initializeApp({projectId:EQUIPMENT_STAGING_PROJECT},"equipment-staging");
    try {
      // The engine verifies the ID token again, including revocation.
      return await stagingEquipmentPilot(app)(match[1],request.data);
    } catch(error) {
      if(error instanceof EquipmentReservationError){
        const code=error.code==="denied"?"permission-denied":
          error.code==="invalid"?"invalid-argument":
          error.code==="capacity"?"resource-exhausted":"failed-precondition";
        throw new HttpsError(code,error.message,{equipmentCode:error.code});
      }
      // Avoid exposing infrastructure details or claiming an uncertain write failed.
      throw new HttpsError("unavailable","The equipment operation was not confirmed.");
    }
  });
