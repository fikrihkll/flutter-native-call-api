package com.example.voip_call.model

import androidx.core.telecom.CallEndpointCompat

data class CallData(
    val callId: String,
    val callerName: String,
    val callerNumber: String,
    val direction: Int,
    val notificationId: Int,
    val callState: CallState = CallState.UNKNOWN,
    val currentEndpoint: CallEndpointCompat? = null,
    /** Unix epoch (ms) when the call first connected (transition into ACTIVE). */
    val connectTimeMillis: Long? = null,
)
