import plistlib,uuid
u=str(uuid.uuid4()).upper()
def var(p): return {"Value":{"string":"\ufffc","attachmentsByRange":{"{0, 1}":{"Type":"ActionOutput","OutputUUID":u,"OutputName":"Shazam Media","Aggrandizements":[{"Type":"WFPropertyVariableAggrandizement","PropertyName":p}]}}},"WFSerializationType":"WFTextTokenString"}
def text(parts):
    s="";at={}
    for x in parts:
        if isinstance(x,tuple): at["{%d, 1}"%len(s)]=var(x[0])["Value"]["attachmentsByRange"]["{0, 1}"]; s+="\ufffc"
        else: s+=x
    return {"Value":{"string":s,"attachmentsByRange":at},"WFSerializationType":"WFTextTokenString"}
out=str(uuid.uuid4()).upper()
w={"WFWorkflowMinimumClientVersion":900,"WFWorkflowMinimumClientVersionString":"900","WFWorkflowClientVersion":"2605.0.5","WFWorkflowIcon":{"WFWorkflowIconStartColor":463140863,"WFWorkflowIconGlyphNumber":59822},"WFWorkflowImportQuestions":[],"WFWorkflowTypes":[],"WFWorkflowInputContentItemClasses":[],"WFWorkflowHasShortcutInputVariables":False,
"WFWorkflowActions":[
 {"WFWorkflowActionIdentifier":"is.workflow.actions.shazamMedia","WFWorkflowActionParameters":{"UUID":u,"WFShazamMediaActionShowWhenRun":False,"WFShazamMediaActionErrorIfNotRecognized":False}},
 {"WFWorkflowActionIdentifier":"is.workflow.actions.gettext","WFWorkflowActionParameters":{"UUID":out,"WFTextActionText":text(["title: ",("Title",),"\nartist: ",("Artist",)])}},
 {"WFWorkflowActionIdentifier":"is.workflow.actions.output","WFWorkflowActionParameters":{"WFOutput":{"Value":{"string":"\ufffc","attachmentsByRange":{"{0, 1}":{"Type":"ActionOutput","OutputUUID":out,"OutputName":"Text"}}},"WFSerializationType":"WFTextTokenString"}}}]}
plistlib.dump(w,open("raw.shortcut","wb"),fmt=plistlib.FMT_BINARY)
