/**
 * App-page workbench: filter by active rebate program and payout period, load period-scoped traces,
 * and bulk-create RebatePayoutAdjustment rows for selected member payouts.
 */
public with sharing class RebateTraceWorkbenchController {
    @AuraEnabled(cacheable=true)
    public static List<RebateTraceTypes.OptionRow> getActiveRebatePrograms() {
        if (!RebateProgram.SObjectType.getDescribe().isAccessible()) {
            return new List<RebateTraceTypes.OptionRow>();
        }
        List<RebateTraceTypes.OptionRow> rows = new List<RebateTraceTypes.OptionRow>();
        for (RebateProgram rp : [
            SELECT Id, Name
            FROM RebateProgram
            WHERE Status = 'Active'
            WITH USER_MODE
            ORDER BY Name
        ]) {
            rows.add(new RebateTraceTypes.OptionRow(rp.Id, rp.Name));
        }
        return rows;
    }

    @AuraEnabled(cacheable=true)
    public static List<RebateTraceTypes.OptionRow> getPayoutPeriodsForProgram(Id rebateProgramId) {
        if (rebateProgramId == null || !RebateProgramPayoutPeriod.SObjectType.getDescribe().isAccessible()) {
            return new List<RebateTraceTypes.OptionRow>();
        }
        List<RebateTraceTypes.OptionRow> rows = new List<RebateTraceTypes.OptionRow>();
        for (RebateProgramPayoutPeriod p : [
            SELECT Id, Name, StartDate, EndDate
            FROM RebateProgramPayoutPeriod
            WHERE RebateProgramId = :rebateProgramId
            WITH USER_MODE
            ORDER BY StartDate DESC NULLS LAST
        ]) {
            String lbl = p.Name;
            if (p.StartDate != null && p.EndDate != null) {
                lbl = p.Name + ' (' + String.valueOf(p.StartDate) + ' – ' + String.valueOf(p.EndDate) + ')';
            }
            rows.add(new RebateTraceTypes.OptionRow(p.Id, lbl));
        }
        return rows;
    }

    @AuraEnabled(cacheable=true)
    public static List<RebateTraceTypes.PeriodTraceRow> getTracesForProgramAndPeriod(Id rebateProgramId, Id payoutPeriodId) {
        if (rebateProgramId == null || payoutPeriodId == null) {
            throw new AuraHandledException(Label.RebateTrace_Error_InvalidWorkbenchParams);
        }

        List<RebateProgramPayoutPeriod> periodCheck = [
            SELECT Id, RebateProgramId
            FROM RebateProgramPayoutPeriod
            WHERE Id = :payoutPeriodId
            WITH USER_MODE
            LIMIT 1
        ];
        if (periodCheck.isEmpty() || periodCheck[0].RebateProgramId != rebateProgramId) {
            throw new AuraHandledException(Label.RebateTrace_Error_PeriodProgramMismatch);
        }

        Set<Id> memberIds = new Set<Id>();
        for (RebateProgramMemberPayout mp : [
            SELECT MemberId
            FROM RebateProgramMemberPayout
            WHERE PeriodId = :payoutPeriodId
            WITH USER_MODE
        ]) {
            memberIds.add(mp.MemberId);
        }
        if (memberIds.isEmpty()) {
            return new List<RebateTraceTypes.PeriodTraceRow>();
        }

        Map<Id, RebateProgramMember> membersById = new Map<Id, RebateProgramMember>(
            [SELECT Id, Name FROM RebateProgramMember WHERE Id IN :memberIds WITH USER_MODE]
        );

        List<Id> orderedMemberIds = new List<Id>(memberIds);
        orderedMemberIds.sort();

        List<RebateTraceTypes.PeriodTraceRow> outRows = new List<RebateTraceTypes.PeriodTraceRow>();
        for (Id memberId : orderedMemberIds) {
            RebateProgramMember m = membersById.get(memberId);
            String memberName = m != null ? m.Name : String.valueOf(memberId);

            List<RebateTraceTypes.TracePath> paths = RebateTraceController.traceFromRebateProgramMemberForPeriod(
                memberId,
                payoutPeriodId
            );
            for (RebateTraceTypes.TracePath path : paths) {
                Id mpId = memberPayoutIdFromPath(path);
                Boolean eligible = mpId != null;
                String rk =
                    String.valueOf(memberId) +
                    ':' +
                    String.valueOf(path.pathIndex) +
                    ':' +
                    (path.payoutSourceId != null ? String.valueOf(path.payoutSourceId) : 'na');

                RebateTraceTypes.PeriodTraceRow row = new RebateTraceTypes.PeriodTraceRow();
                row.rowKey = rk;
                row.rebateProgramMemberId = memberId;
                row.rebateProgramMemberName = memberName;
                row.rebateProgramMemberPayoutId = mpId;
                row.adjustmentEligible = eligible;
                row.path = path;
                outRows.add(row);
            }
        }
        return outRows;
    }

    private static Id memberPayoutIdFromPath(RebateTraceTypes.TracePath path) {
        if (path == null || path.steps == null) {
            return null;
        }
        for (RebateTraceTypes.TraceStep s : path.steps) {
            if (s != null && s.objectApiName == 'RebateProgramMemberPayout' && s.recordId != null) {
                return s.recordId;
            }
        }
        return null;
    }

    @AuraEnabled
    public static List<Id> createPayoutAdjustmentsForMemberPayouts(
        List<Id> rebateProgramMemberPayoutIds,
        Decimal adjustmentAmount,
        String comments,
        String statusValue
    ) {
        if (rebateProgramMemberPayoutIds == null || rebateProgramMemberPayoutIds.isEmpty()) {
            return new List<Id>();
        }

        Schema.DescribeSObjectResult dAdj = RebatePayoutAdjustment.SObjectType.getDescribe();
        if (!dAdj.isCreateable()) {
            throw new AuraHandledException(Label.RebateTrace_Error_AdjustmentNoCreate);
        }

        if (!isFieldCreateable(RebatePayoutAdjustment.SObjectType, 'RebateProgramMemberPayoutId') ||
            !isFieldCreateable(RebatePayoutAdjustment.SObjectType, 'AdjustmentAmount') ||
            !isFieldCreateable(RebatePayoutAdjustment.SObjectType, 'Comments') ||
            !isFieldCreateable(RebatePayoutAdjustment.SObjectType, 'Name') ||
            !isFieldCreateable(RebatePayoutAdjustment.SObjectType, 'Status')) {
            throw new AuraHandledException(Label.RebateTrace_Error_AdjustmentNoCreate);
        }

        if (adjustmentAmount == null) {
            throw new AuraHandledException(Label.RebateTrace_Error_AdjustmentAmountRequired);
        }

        String statusToUse = resolveAdjustmentStatus(statusValue);

        Set<Id> uniquePayoutIds = new Set<Id>();
        for (Id pid : rebateProgramMemberPayoutIds) {
            if (pid != null) {
                uniquePayoutIds.add(pid);
            }
        }
        if (uniquePayoutIds.isEmpty()) {
            return new List<Id>();
        }

        String commentBody = String.isBlank(comments) ? ' ' : comments;

        List<RebatePayoutAdjustment> toInsert = new List<RebatePayoutAdjustment>();
        Integer seq = 0;
        Long base = Datetime.now().getTime();
        for (Id mpId : uniquePayoutIds) {
            seq++;
            RebatePayoutAdjustment adj = new RebatePayoutAdjustment();
            adj.RebateProgramMemberPayoutId = mpId;
            adj.AdjustmentAmount = adjustmentAmount;
            adj.Comments = commentBody;
            adj.Status = statusToUse;
            adj.Name = 'Workbench-' + String.valueOf(base) + '-' + String.valueOf(seq);
            toInsert.add(adj);
        }

        List<Id> createdIds = new List<Id>();
        Database.SaveResult[] results = Database.insert(toInsert, false, AccessLevel.USER_MODE);
        List<String> errs = new List<String>();
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                createdIds.add(results[i].getId());
            } else {
                for (Database.Error err : results[i].getErrors()) {
                    errs.add(err.getMessage());
                }
            }
        }
        if (!errs.isEmpty() && createdIds.isEmpty()) {
            throw new AuraHandledException(String.join(errs, ' '));
        }
        return createdIds;
    }

    private static Boolean isFieldCreateable(Schema.SObjectType objectType, String fieldApiName) {
        Map<String, Schema.SObjectField> fieldMap = objectType.getDescribe().fields.getMap();
        String key = fieldApiName.toLowerCase();
        if (!fieldMap.containsKey(key)) {
            return false;
        }
        return fieldMap.get(key).getDescribe().isCreateable();
    }

    private static final Set<String> ADJUSTMENT_STATUS_VALUES = new Set<String>{ 'InReview', 'Approved', 'Rejected' };

    private static String resolveAdjustmentStatus(String requested) {
        if (String.isBlank(requested)) {
            return 'InReview';
        }
        for (String allowed : ADJUSTMENT_STATUS_VALUES) {
            if (allowed.equalsIgnoreCase(requested)) {
                return allowed;
            }
        }
        return 'InReview';
    }
}
