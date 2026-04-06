public class RebateTraceTypes {
    public class TracePath {
        @AuraEnabled public Integer pathIndex;
        @AuraEnabled public List<TraceStep> steps;
        @AuraEnabled public Decimal calculatedRebateAmount;
        @AuraEnabled public Id opportunityId;
        @AuraEnabled public String opportunityName;
    }

    public class TraceStep {
        @AuraEnabled public Integer stepOrder;
        @AuraEnabled public String objectLabel;
        @AuraEnabled public String objectApiName;
        @AuraEnabled public Id recordId;
        @AuraEnabled public String recordName;
        @AuraEnabled public Decimal rebateAmount;
    }
}
